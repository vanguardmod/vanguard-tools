#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 VanguardMod Project Contributors
#
# SC2317 ("command appears to be unreachable", shellcheck <= 0.10) and
# SC2329 ("function is never invoked", shellcheck 0.11+): banlist_loop
# belongs to the block shared with the Pterodactyl egg (which runs it) and
# is unused here; the block must stay byte-identical, so it is kept, not
# trimmed.
# shellcheck disable=SC2317,SC2329
#
# =============================================================================
# fetch-banlist.sh: keep the VanguardMod global ban list current on a server
# -----------------------------------------------------------------------------
# Why this exists: the mod enforces the VanguardMod global ban list (cvar
# vg_banlist, default 1), but it does NOT download the list. It verifies the
# signed file <fs_homepath>/<fs_game>/vanguardmod/banlist.txt at every map
# start, and newer builds re-read it within about a minute after it changes.
# Something has to put that file there. Servers run by the VanguardMod
# Pterodactyl egg (vanguardmod/vanguard-egg) do it themselves; this script
# is the same fetcher for every other server: run it from cron or the
# systemd timer next to it, every 5 minutes, as the user that runs the
# game server.
#
# Usage:
#   fetch-banlist.sh [-q | -v] [-u URL] TARGET
#
#   TARGET  one of
#             the server's mod directory <fs_homepath>/<fs_game>,
#               e.g. ~/.etlegacy/vanguard  (the usual choice)
#             its vanguardmod/ subdirectory
#             the full path of banlist.txt
#           or set VG_BANLIST_FILE instead (full path of banlist.txt).
#   -u URL  where to download from (https only). Default: VG_BANLIST_URL
#           from the environment, else https://vanguardmod.com/api/v1/banlist
#   -q      quiet: print nothing unless something is wrong (for cron, which
#           mails every output)
#   -v      verbose: also print the URL and the file before the result
#
# Output: one status line ("banlist: updated to serial N", "banlist: not
# modified", "banlist: fetch failed (HTTP 503) - current file kept", ...).
# Problems go to stderr.
#
# Exit codes:
#   0   the list was updated, or it is unchanged
#   1   a problem (website down, error page, broken or older list, no
#       curl); the file on disk was NOT touched
#   64  usage error (unknown option, no or invalid TARGET, invalid URL)
#
# Safety rules (all in the shared block below): https only, 20 s timeout,
# 4 MiB cap; only a complete "VGBANLIST 1" file whose serial is not older
# than the one on disk replaces it, only when the bytes differ, and only
# by an atomic rename. The mod checks the Ed25519 signature, the expiry and
# the serial itself; this script never weakens that.
# =============================================================================

set -euo pipefail

# >>> banlist-fetch shared block >>>
# Fetch the VanguardMod global ban list (a signed "VGBANLIST 1" file) and
# install it atomically where the mod reads it. This block is kept
# BYTE-IDENTICAL in three places; change all of them together:
#   - egg/vanguard-start.sh       vanguardmod/vanguard-egg (Pterodactyl egg)
#   - egg/vanguard-start.sh       the dev egg (same file)
#   - banlist/fetch-banlist.sh    vanguardmod/vanguard-tools (cron/systemd)
# The tests of each repo pin the block's SHA-256, so an edit in one copy
# fails CI until the pinned value (and the other copies) are updated.
#
# Why the shell checks only the SHAPE and not the signature: the mod
# verifies the Ed25519 signature, the expiry and the serial (rollback
# guard) itself, at map start and whenever the file changes; the image has
# no tool to verify Ed25519. The shape check only makes sure that an error
# page, a captive-portal answer or a truncated download never replaces a
# good list on disk.
#
# Needs: bash 4+, curl, coreutils (head, tail, wc, mv), cmp, grep, sed.

BANLIST_DEFAULT_URL="https://vanguardmod.com/api/v1/banlist"
# The mod refuses lists larger than 4 MiB (VG_BL_MAX_BYTES), so a bigger
# answer is never useful; curl stops at this size too.
BANLIST_MAX_BYTES=4194304

# banlist_url_ok URL: true for a plain https:// URL. The value comes from an
# environment variable; quotes, spaces and control characters must never
# reach curl's arguments, and plain http is refused (the answer decides who
# can play, so it must come over TLS even though the mod checks the
# signature).
banlist_url_ok() {
    printf '%s' "$1" | LC_ALL=C grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~%/+=?&-]*)?$'
}

# banlist_serial FILE: print the serial of a list file (line 2, "serial N",
# canonical decimal: no leading zero, at most 20 digits), or nothing.
banlist_serial() {
    sed -n -E '2s/^serial (0|[1-9][0-9]{0,19})$/\1/p' "$1" 2>/dev/null
}

# banlist_serial_lt A B: true when serial A is smaller than serial B. Both
# are canonical decimals (see banlist_serial), so the longer one is bigger
# and equal lengths compare as text. Shell arithmetic would overflow at
# 2^63, the contract allows up to 2^64-1.
banlist_serial_lt() {
    if [ "${#1}" -ne "${#2}" ]; then
        [ "${#1}" -lt "${#2}" ]
        return
    fi
    [[ "$1" < "$2" ]]
}

# banlist_shape_ok FILE: true when FILE looks like a complete "VGBANLIST 1"
# file: 1..4 MiB, no CR byte, first line "VGBANLIST 1", line 2 a serial,
# last line "sig <88 base64 chars>" ending in LF.
banlist_shape_ok() {
    local f="$1" size
    size=$(( $(wc -c 2>/dev/null < "$f" || echo 0) ))
    [ "$size" -gt 0 ] && [ "$size" -le "$BANLIST_MAX_BYTES" ] || return 1
    if LC_ALL=C grep -q $'\r' "$f"; then return 1; fi
    [ "$(head -n1 "$f")" = "VGBANLIST 1" ] || return 1
    [ -n "$(banlist_serial "$f")" ] || return 1
    tail -n1 "$f" | LC_ALL=C grep -Eqx 'sig [A-Za-z0-9+/]{86}==' || return 1
    # $(...) drops a trailing LF: empty output = the file ends with LF.
    [ -z "$(tail -c1 "$f")" ]
}

# banlist_validators HEADERS: set BL_ETAG and BL_LASTMOD from the response
# headers curl wrote (-D). After a redirect the file holds several
# responses; a status line starts a new one, so only the final answer's
# validators count. Values with control characters or over 200 bytes are
# dropped (they are sent back as request headers next time).
banlist_validators() {
    local line name value
    BL_ETAG=""
    BL_LASTMOD=""
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in
            HTTP/*) BL_ETAG=""; BL_LASTMOD=""; continue ;;
            *:*) ;;
            *) continue ;;
        esac
        name="${line%%:*}"
        value="${line#*:}"
        value="${value#"${value%%[! ]*}"}"
        if ! printf '%s' "$value" | LC_ALL=C grep -Eqx '[[:print:]]{1,200}'; then
            continue
        fi
        case "${name,,}" in
            etag) BL_ETAG="$value" ;;
            last-modified) BL_LASTMOD="$value" ;;
        esac
    done < "$1"
}

# banlist_fetch FILE URL: one conditional download of the list into FILE.
# Prints ONE short status line and returns
#   0  FILE was replaced by a newer list
#   1  nothing to do (304 Not Modified, or the same bytes again)
#   2  a problem; the current FILE is kept untouched
# Rules:
#   - temp files live in FILE's directory, so the final mv is an atomic
#     rename: the mod never reads a half-written list
#   - FILE is only rewritten when the bytes differ, so its size and mtime
#     change only on a real change (the mod re-reads the file when they do)
#   - an answer with a LOWER serial than the file on disk is refused: the
#     mod would ignore it as a rollback, and after the next map change the
#     server would have no list at all
#   - conditional GET: the ETag / Last-Modified of the last accepted answer
#     are stored next to FILE (<name>.etag, <name>.last-modified) and sent
#     back (If-None-Match / If-Modified-Since), so an unchanged list costs
#     one small 304 answer
banlist_fetch() {
    local dest="$1" url="$2" dir base tmp hdr code rc=0 serial cur why
    local -a args
    dir="$(dirname "$dest")"
    base="${dest%.txt}"
    if ! mkdir -p "$dir" 2>/dev/null; then
        echo "banlist: cannot create $dir - current file kept"
        return 2
    fi
    # Leftovers of a fetch that was killed mid-way (server stopped during
    # a download); an hour is far longer than any fetch can take.
    find "$dir" -maxdepth 1 -name '.banlist-fetch.*' -mmin +60 -delete 2>/dev/null || true
    tmp="$dir/.banlist-fetch.$BASHPID.part"
    hdr="$dir/.banlist-fetch.$BASHPID.hdr"
    # --proto/--proto-redir: https only, also after a redirect. No --fail:
    # the status code is read with -w so 304 and errors can be told apart.
    args=(-sS --proto '=https' --proto-redir '=https' --max-redirs 3
          --connect-timeout 10 --max-time 20 --max-filesize "$BANLIST_MAX_BYTES"
          -A "vanguardmod-banlist-fetch/1" -D "$hdr" -o "$tmp" -w '%{http_code}')
    # Validators only when there is a file they describe: a 304 without a
    # file would leave the server without a list.
    if [ -s "$dest" ]; then
        if [ -s "$base.etag" ]; then
            args+=(-H "If-None-Match: $(head -n1 "$base.etag")")
        fi
        if [ -s "$base.last-modified" ]; then
            args+=(-H "If-Modified-Since: $(head -n1 "$base.last-modified")")
        fi
    fi
    code="$(curl "${args[@]}" "$url" 2>/dev/null)" || rc=$?
    if [ "$rc" -ne 0 ]; then
        rm -f "$tmp" "$hdr"
        case "$rc" in
            6|7) why="server not reachable" ;;
            28) why="timed out" ;;
            35|51|58|60) why="TLS error $rc" ;;
            63) why="answer larger than 4 MiB" ;;
            *) why="curl error $rc" ;;
        esac
        echo "banlist: fetch failed ($why) - current file kept"
        return 2
    fi
    case "$code" in
        200) ;;
        304)
            rm -f "$tmp" "$hdr"
            echo "banlist: not modified"
            return 1 ;;
        *)
            rm -f "$tmp" "$hdr"
            echo "banlist: fetch failed (HTTP $code) - current file kept"
            return 2 ;;
    esac
    if ! banlist_shape_ok "$tmp"; then
        rm -f "$tmp" "$hdr"
        echo "banlist: the answer is not a complete VGBANLIST 1 file - current file kept"
        return 2
    fi
    serial="$(banlist_serial "$tmp")"
    cur=""
    if [ -f "$dest" ]; then cur="$(banlist_serial "$dest")"; fi
    if [ -n "$cur" ] && banlist_serial_lt "$serial" "$cur"; then
        rm -f "$tmp" "$hdr"
        echo "banlist: the server sent serial $serial, older than serial $cur on disk - current file kept"
        return 2
    fi
    banlist_validators "$hdr"
    rm -f "$hdr"
    if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then
        rm -f "$tmp"
        rc=1
    elif mv -f "$tmp" "$dest"; then
        rc=0
    else
        rm -f "$tmp"
        echo "banlist: cannot replace $dest - current file kept"
        return 2
    fi
    # Remember the validators of the answer now on disk (or forget stale
    # ones the server no longer sends). Small files, written in place: a
    # broken one only costs one full download next time.
    if [ -n "$BL_ETAG" ]; then printf '%s\n' "$BL_ETAG" > "$base.etag"; else rm -f "$base.etag"; fi
    if [ -n "$BL_LASTMOD" ]; then printf '%s\n' "$BL_LASTMOD" > "$base.last-modified"; else rm -f "$base.last-modified"; fi
    if [ "$rc" -eq 0 ]; then
        echo "banlist: updated to serial $serial"
    else
        echo "banlist: unchanged (serial $serial)"
    fi
    return "$rc"
}

# banlist_loop PID FILE URL INTERVAL: fetch every INTERVAL seconds (plus a
# small random delay, so servers restarted together do not all ask at the
# same second) for as long as process PID lives. Logs a status line only
# when it differs from the previous one (with a UTC time stamp), so a long
# outage or a stream of "not modified" answers writes one line, not one
# per round. Waits in steps of at most 5 s and checks PID after each, so
# it ends within seconds after the server; it reads nothing from stdin.
banlist_loop() {
    local pid="$1" dest="$2" url="$3" interval="$4" step=5 waited jitter line last=""
    if [ "$interval" -lt "$step" ]; then step="$interval"; fi
    while :; do
        jitter=$(( RANDOM % (interval / 10 + 1) ))
        waited=0
        while [ "$waited" -lt $(( interval + jitter )) ]; do
            kill -0 "$pid" 2>/dev/null || return 0
            sleep "$step"
            waited=$(( waited + step ))
        done
        kill -0 "$pid" 2>/dev/null || return 0
        line="$(banlist_fetch "$dest" "$url")"
        if [ "$line" != "$last" ]; then
            printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$line"
            last="$line"
        fi
    done
}
# <<< banlist-fetch shared block <<<

# --- Command line ------------------------------------------------------------

# usage MESSAGE: explain and stop with exit code 64 (EX_USAGE), so a typo in
# a cron line or unit is told apart from a temporary network problem.
usage() {
    printf 'fetch-banlist.sh: %s\n' "$1" >&2
    printf 'usage: fetch-banlist.sh [-q | -v] [-u URL] TARGET   (see the header of this script)\n' >&2
    exit 64
}

QUIET=0
VERBOSE=0
URL="${VG_BANLIST_URL:-$BANLIST_DEFAULT_URL}"
while getopts ':qvu:h' opt; do
    case "$opt" in
        q) QUIET=1 ;;
        v) VERBOSE=1 ;;
        u) URL="$OPTARG" ;;
        # -h: the header comment above is the manual.
        h) sed -n '/^# fetch-banlist.sh:/,/^# =====/p' "$0"; exit 0 ;;
        :) usage "-$OPTARG needs a value" ;;
        *) usage "unknown option -$OPTARG" ;;
    esac
done
shift $((OPTIND - 1))
[ $# -le 1 ] || usage "only one TARGET"

# Resolve the list file. The mod reads <fs_homepath>/<fs_game>/vanguardmod/
# banlist.txt, so the directory ABOVE vanguardmod/ (the mod directory) must
# exist: a missing one is a typo in the path, and creating it would hide
# the mistake while the server keeps running without a list.
TARGET="${1:-}"
if [ -n "$TARGET" ]; then
    case "${TARGET%/}" in
        *.txt) FILE="$TARGET" ;;
        vanguardmod|*/vanguardmod) FILE="${TARGET%/}/banlist.txt" ;;
        *) FILE="${TARGET%/}/vanguardmod/banlist.txt" ;;
    esac
elif [ -n "${VG_BANLIST_FILE:-}" ]; then
    FILE="$VG_BANLIST_FILE"
else
    usage "no TARGET (the server's mod directory, e.g. ~/.etlegacy/vanguard)"
fi
MODDIR="$(dirname "$(dirname "$FILE")")"
[ -d "$MODDIR" ] || usage "$MODDIR does not exist (TARGET must be the server's <fs_homepath>/<fs_game> directory)"
banlist_url_ok "$URL" || usage "URL '$URL' is not a plain https:// URL"
command -v curl >/dev/null 2>&1 || { echo "banlist: curl is not installed - current file kept" >&2; exit 1; }

if [ "$VERBOSE" = 1 ]; then
    printf 'banlist: %s -> %s\n' "$URL" "$FILE"
fi
rc=0
line="$(banlist_fetch "$FILE" "$URL")" || rc=$?
case "$rc" in
    0|1)
        # Updated or unchanged: success. Quiet mode prints nothing.
        [ "$QUIET" = 1 ] || printf '%s\n' "$line"
        exit 0 ;;
    *)
        printf '%s\n' "$line" >&2
        exit 1 ;;
esac
