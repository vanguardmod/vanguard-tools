#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 VanguardMod Project Contributors
#
# run_tests.sh — offline tests of banlist/fetch-banlist.sh (CI + local).
#
# Usage: banlist/tests/run_tests.sh
#   needs bash, coreutils, grep, sed, cmp; python3 + openssl for the real
#   HTTPS cases (skipped with a notice without openssl); shellcheck if
#   installed.
#
# Why: this script decides whether a server knows who is banned. A broken
# fetcher either lets banned players in (no or stale list) or, worse,
# replaces a good list with junk. So every rule is pinned:
#   1.  the fetch block is byte-identical to the one in the Pterodactyl
#       egg (vanguardmod/vanguard-egg egg/vanguard-start.sh): pinned SHA-256
#   2.  usage errors exit 64 and touch nothing
#   3.  TARGET forms: mod directory, vanguardmod/ directory, full path,
#       VG_BANLIST_FILE
#   4.  good list -> installed byte for byte, exit 0; -q silent; -v verbose;
#       https only, timeouts and the size cap on curl's command line
#   5.  same list again -> not rewritten (inode + mtime), validators sent
#   6.  304 -> exit 0, file kept
#   7.  HTTP error / HTML page / CRLF / truncated / older serial / timeout
#       -> exit 1, message on stderr, file kept
#   8.  VG_BANLIST_URL from the environment; -u wins over it
#   9.  no curl -> exit 1, file kept
#   10. real curl against a local HTTPS server: install, then 304 via
#       If-Modified-Since, untrusted certificate refused
#   11. the systemd units and the cron example call the script with -q
#       every 5 minutes
# A stub "curl" first on PATH answers from files in $STUB and logs every
# request; the real-curl cases use a throw-away certificate via
# CURL_CA_BUNDLE.

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TOOL="$HERE/../fetch-banlist.sh"
WORK="$(mktemp -d)"
PASS=0
FAIL=0
PIDS=()

cleanup() {
    local p
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
    rm -rf "${WORK:?}"
}
trap cleanup EXIT

ok()  { echo "  [ok]   $*"; PASS=$((PASS + 1)); }
bad() { echo "  [FAIL] $*"; FAIL=$((FAIL + 1)); }
check() {
    local what="$1"; shift
    if "$@"; then ok "$what"; else bad "$what"; fi
}

# SHA-256 of the block between the "banlist-fetch shared block" markers.
# The same value is pinned in vanguardmod/vanguard-egg tests/banlist.sh
# (and the dev egg). Change every copy of the block together, then this.
SHARED_BLOCK_SHA256="7eba1a3328e88a87e466765b9736f1232780b2e719f5c29e6960775fee3411bd"

# --- Fixture -------------------------------------------------------------------
MOD="$WORK/home/.etlegacy/vanguard"     # a server's <fs_homepath>/<fs_game>
mkdir -p "$MOD"
LIST="$MOD/vanguardmod/banlist.txt"

STUB="$WORK/stub"
mkdir -p "$STUB" "$WORK/bin"
cat > "$WORK/bin/curl" <<'EOF'
#!/bin/bash
STUB="@@STUB@@"
out="" hdr="" url="" all="$*"
reqh=()
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -D) hdr="$2"; shift 2 ;;
        -H) reqh+=("$2"); shift 2 ;;
        -w|-A|-z|--proto|--proto-redir|--max-redirs|--connect-timeout|--max-time|--max-filesize) shift 2 ;;
        -*) shift ;;
        *) url="$1"; shift ;;
    esac
done
{
    echo "URL $url"
    for h in "${reqh[@]}"; do echo "H $h"; done
    echo "ARGS $all"
    echo "--"
} >> "$STUB/calls"
rc="$(cat "$STUB/exit" 2>/dev/null || echo 0)"
if [ "$rc" != 0 ]; then printf '000'; exit "$rc"; fi
status="$(cat "$STUB/status")"
{
    printf 'HTTP/1.1 %s Stub\r\n' "$status"
    if [ -f "$STUB/headers" ]; then sed 's/$/\r/' "$STUB/headers"; fi
    printf '\r\n'
} > "$hdr"
if [ "$status" != 304 ] && [ -f "$STUB/body" ]; then cp "$STUB/body" "$out"; fi
printf '%s' "$status"
EOF
sed -i "s|@@STUB@@|$STUB|" "$WORK/bin/curl"
chmod +x "$WORK/bin/curl"

SIG="$(printf 'A%.0s' $(seq 86))=="
# mklist SERIAL: a list with the contract's shape (the signature is the
# mod's job, so a dummy one is fine here).
mklist() {
    printf 'VGBANLIST 1\nserial %s\nissued 1796428800\nexpires 1797033600\nkeyid 0123456789abcdef\nkeypub AAAA\nkeynotafter 1827964800\nkeycert AAAA\ncount 0\nsig %s\n' "$1" "$SIG"
}
# serve STATUS [SERIAL]: what the stub answers next.
serve() {
    rm -f "$STUB/exit" "$STUB/body"
    echo "$1" > "$STUB/status"
    if [ -n "${2:-}" ]; then mklist "$2" > "$STUB/body"; fi
    printf 'ETag: "e-%s"\nLast-Modified: Sun, 13 Dec 2026 10:00:00 GMT\n' "${2:-none}" > "$STUB/headers"
}

# run [ARGS...]: the tool with the stub curl; RC, out.txt (stdout), err.txt.
run() {
    rm -f "$STUB/calls"
    set +e
    PATH="${TEST_PATH:-$WORK/bin:$PATH}" "${RUN_ENV[@]}" bash "$TOOL" "$@" > "$WORK/out.txt" 2> "$WORK/err.txt"
    RC=$?
    set -e
}
# env options (-u) must come before NAME=VALUE: env stops parsing
# options at the first assignment.
RUN_ENV=(env -u VG_BANLIST_URL -u VG_BANLIST_FILE)
out_has() { grep -qF -- "$1" "$WORK/out.txt"; }
err_has() { grep -qF -- "$1" "$WORK/err.txt"; }
called() { grep -qF -- "$1" "$STUB/calls" 2>/dev/null; }
fileid() { stat -c '%i %y' "$1"; }
no_temp() { ! compgen -G "$(dirname "$LIST")/.banlist-fetch.*" >/dev/null; }

echo "1. shared block"
got="$(sed -n '/^# >>> banlist-fetch shared block >>>$/,/^# <<< banlist-fetch shared block <<<$/p' "$TOOL" | sha256sum | cut -d' ' -f1)"
if [ "$got" = "$SHARED_BLOCK_SHA256" ]; then
    ok "block matches the pinned SHA-256 (same as the egg's start script)"
else
    bad "block changed: SHA-256 $got - update every copy (see the block header) and SHARED_BLOCK_SHA256"
fi
check "script parses" bash -n "$TOOL"
if command -v shellcheck >/dev/null 2>&1; then
    check "shellcheck" shellcheck "$TOOL" "$0"
else
    echo "  (shellcheck not installed - skipped)"
fi

echo "2. usage errors"
serve 200 1001
run
check "no TARGET -> 64" test "$RC" = 64
run "$WORK/nope/vanguard"
check "missing mod directory -> 64" test "$RC" = 64
check "names the directory" err_has "$WORK/nope/vanguard does not exist"
run -u "http://vanguardmod.com/api/v1/banlist" "$MOD"
check "http URL -> 64" test "$RC" = 64
run -u 'https://x.org/";rm' "$MOD"
check "URL with quote/; -> 64" test "$RC" = 64
run -x "$MOD"
check "unknown option -> 64" test "$RC" = 64
run "$MOD" "$MOD"
check "two TARGETs -> 64" test "$RC" = 64
check "nothing fetched on usage errors" test ! -e "$STUB/calls"
check "no file created on usage errors" test ! -e "$LIST"
run -h
check "-h prints the manual" out_has "fetch-banlist.sh: keep the VanguardMod global ban list current"

echo "3./4. good list"
serve 200 1001
run "$MOD"
check "exit 0" test "$RC" = 0
check "prints updated" out_has "banlist: updated to serial 1001"
check "installed byte for byte" cmp -s "$STUB/body" "$LIST"
check "default URL" called "URL https://vanguardmod.com/api/v1/banlist"
check "https only, timeouts, size cap" called "--proto =https --proto-redir =https --max-redirs 3 --connect-timeout 10 --max-time 20 --max-filesize 4194304"
check "ETag stored" grep -qx '"e-1001"' "$MOD/vanguardmod/banlist.etag"
check "no temp files left" no_temp
serve 200 1002
run -q "$MOD/vanguardmod"
check "vanguardmod/ form: exit 0" test "$RC" = 0
check "vanguardmod/ form: installed" cmp -s "$STUB/body" "$LIST"
check "-q: no output" test ! -s "$WORK/out.txt"
serve 200 1003
run -v "$LIST"
check "full-path form: installed" cmp -s "$STUB/body" "$LIST"
check "-v: names URL and file" out_has "banlist: https://vanguardmod.com/api/v1/banlist -> $LIST"
serve 200 1004
RUN_ENV=(env -u VG_BANLIST_URL VG_BANLIST_FILE="$LIST")
run
# env options (-u) must come before NAME=VALUE: env stops parsing
# options at the first assignment.
RUN_ENV=(env -u VG_BANLIST_URL -u VG_BANLIST_FILE)
check "VG_BANLIST_FILE form: installed" cmp -s "$STUB/body" "$LIST"

echo "5. same list again"
before="$(fileid "$LIST")"
sleep 0.05
run "$MOD"
check "exit 0" test "$RC" = 0
check "prints unchanged" out_has "banlist: unchanged (serial 1004)"
check "not rewritten (same inode + mtime)" test "$before" = "$(fileid "$LIST")"
check "If-None-Match sent" called 'H If-None-Match: "e-1004"'
check "If-Modified-Since sent" called "H If-Modified-Since: Sun, 13 Dec 2026 10:00:00 GMT"

echo "6. 304"
serve 304
run -q "$MOD"
check "exit 0, quiet" test "$RC" = 0 -a ! -s "$WORK/out.txt"
check "file kept" test "$before" = "$(fileid "$LIST")"

echo "7. problems keep the file"
serve 503
run -q "$MOD"
check "HTTP 503 -> exit 1" test "$RC" = 1
check "HTTP 503 -> stderr even with -q" err_has "banlist: fetch failed (HTTP 503) - current file kept"
serve 200
printf '<html>maintenance</html>\n' > "$STUB/body"
run "$MOD"
check "HTML page -> exit 1" test "$RC" = 1
check "HTML page -> refused" err_has "not a complete VGBANLIST 1 file"
mklist 1005 > "$WORK/full.txt"
sed 's/$/\r/' "$WORK/full.txt" > "$STUB/body"
run "$MOD"
check "CRLF -> exit 1" test "$RC" = 1
head -n 4 "$WORK/full.txt" > "$STUB/body"
run "$MOD"
check "truncated -> exit 1" test "$RC" = 1
serve 200 999
run "$MOD"
check "older serial -> exit 1" test "$RC" = 1
check "older serial -> named" err_has "the server sent serial 999, older than serial 1004 on disk"
serve 200 1005
echo 28 > "$STUB/exit"
run "$MOD"
check "timeout -> exit 1" test "$RC" = 1
check "timeout -> named" err_has "banlist: fetch failed (timed out)"
check "file kept through all problems" test "$before" = "$(fileid "$LIST")"
check "no temp files left" no_temp

echo "8. URL sources"
serve 304
RUN_ENV=(env -u VG_BANLIST_FILE VG_BANLIST_URL="https://staging.example.org/api/v1/banlist")
run "$MOD"
check "VG_BANLIST_URL used" called "URL https://staging.example.org/api/v1/banlist"
run -u "https://mirror.example.org/banlist" "$MOD"
check "-u wins over VG_BANLIST_URL" called "URL https://mirror.example.org/banlist"
# env options (-u) must come before NAME=VALUE: env stops parsing
# options at the first assignment.
RUN_ENV=(env -u VG_BANLIST_URL -u VG_BANLIST_FILE)

echo "9. no curl"
mkdir -p "$WORK/nocurl"
for t in bash env cat dirname grep head mkdir sed; do ln -sf "$(command -v "$t")" "$WORK/nocurl/$t"; done
TEST_PATH="$WORK/nocurl" run "$MOD"
check "exit 1" test "$RC" = 1
check "says so" err_has "curl is not installed"
check "file kept" test "$before" = "$(fileid "$LIST")"

echo "10. real curl over HTTPS"
if ! command -v openssl >/dev/null 2>&1; then
    echo "  skipped: openssl not found (needed for the throw-away certificate)"
else
    WWW="$WORK/www"
    mkdir -p "$WWW/api/v1"
    mklist 2001 > "$WWW/api/v1/banlist"
    openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=127.0.0.1" \
        -addext "subjectAltName=IP:127.0.0.1" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1
    PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
    cat > "$WORK/https.py" <<'EOF'
import functools, http.server, ssl, sys
port, root, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=root)
httpd = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
httpd.serve_forever()
EOF
    python3 "$WORK/https.py" "$PORT" "$WWW" "$WORK/cert.pem" "$WORK/key.pem" >"$WORK/https.log" 2>&1 &
    PIDS+=("$!")
    for _ in $(seq 100); do
        curl -s --cacert "$WORK/cert.pem" -o /dev/null "https://127.0.0.1:$PORT/api/v1/banlist" && break
        sleep 0.1
    done
    rm -rf "$MOD/vanguardmod"
    URL="https://127.0.0.1:$PORT/api/v1/banlist"
    RUN_ENV=(env -u VG_BANLIST_URL -u VG_BANLIST_FILE CURL_CA_BUNDLE="$WORK/cert.pem")
    TEST_PATH="$PATH" run -u "$URL" "$MOD"
    check "real: exit 0" test "$RC" = 0
    check "real: installed byte for byte" cmp -s "$WWW/api/v1/banlist" "$LIST"
    before="$(fileid "$LIST")"
    TEST_PATH="$PATH" run -u "$URL" "$MOD"
    check "real: 304 via If-Modified-Since" out_has "banlist: not modified"
    check "real: file kept" test "$before" = "$(fileid "$LIST")"
    RUN_ENV=(env -u CURL_CA_BUNDLE -u VG_BANLIST_URL -u VG_BANLIST_FILE)
    TEST_PATH="$PATH" run -u "$URL" "$MOD"
    check "real: untrusted certificate -> exit 1" test "$RC" = 1
    check "real: TLS error named" err_has "banlist: fetch failed (TLS error 60)"
    RUN_ENV=(env -u VG_BANLIST_URL -u VG_BANLIST_FILE)
fi

echo "11. systemd units and cron example"
U="$HERE/../systemd"
check "service runs the script quietly" grep -q '^ExecStart=.*/banlist/fetch-banlist.sh -q ' "$U/vanguard-banlist.service"
check "service is a oneshot as the server's user" grep -qx 'Type=oneshot' "$U/vanguard-banlist.service"
check "timer: every 5 minutes" grep -qx 'OnUnitActiveSec=5min' "$U/vanguard-banlist.timer"
check "timer starts the service" grep -qx 'Unit=vanguard-banlist.service' "$U/vanguard-banlist.timer"
check "cron: every 5 minutes, quiet" grep -Eq '^[0-9]-59/5 \* \* \* \* .*/banlist/fetch-banlist.sh -q ' "$HERE/../cron.example"
if command -v systemd-analyze >/dev/null 2>&1; then
    # Verify a copy whose ExecStart points at an existing binary and whose
    # user exists (the shipped values are placeholders to edit).
    mkdir -p "$WORK/units"
    sed "s|^User=.*|User=$(id -un)|; s|^Group=.*|Group=$(id -gn)|; s|^ExecStart=[^ ]*|ExecStart=$(command -v true)|" \
        "$U/vanguard-banlist.service" > "$WORK/units/vanguard-banlist.service"
    cp "$U/vanguard-banlist.timer" "$WORK/units/"
    check "systemd-analyze verify" systemd-analyze verify "$WORK/units/vanguard-banlist.service" "$WORK/units/vanguard-banlist.timer"
else
    echo "  (systemd-analyze not installed - skipped)"
fi

echo
echo "banlist tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
