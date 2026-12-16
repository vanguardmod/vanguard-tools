#!/usr/bin/env bash
# SC2015 ("A && B || C is not if-then-else"): ok() always returns 0, so
# the "cond && ok ... || bad ..." lines below are exactly if-then-else.
# shellcheck disable=SC2015
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 VanguardMod Project Contributors
#
# run_tests.sh — offline tests of the official-servers package (CI + local).
#
# Usage: tests/run_tests.sh
#   needs bash, awk, sed, grep; the profile check needs a Python with the
#   config builder installed ($VG_PYTHON or python3, see
#   tools/build-configs.sh) and is skipped with a notice without it, unless
#   VG_REQUIRE_CB=1 (CI sets that, so a stale profile.cfg never passes).
#
# What is covered, and why each matters on a live server:
#   1. scripts parse (bash -n) and, if installed, pass shellcheck;
#   2. profile.cfg files match the config-builder profiles (no hand edits,
#      no stale copy after a profile change);
#   3. the shipped package refuses to start: every instance still has
#      placeholders, check-secrets.sh exits 1, run.sh exits 78;
#   4. check-secrets.sh accepts good secrets and refuses short, reused and
#      injection-prone ones (";" would run console commands);
#   5. the insanity sidecars only use map-settable keys with legal values,
#      every map in a rotation is a stock pak0 map, and every insanity map
#      has a sidecar;
#   5b. the one-mode instances (hns ... crazy): own mode and name, bot
#      counts in omni-bot.cfg, every rotation map stock or covered by
#      fastdl-maps.txt, crazy's per-map files complete;
#   6. install.sh renders units without leftover @...@ placeholders and
#      never overwrites admin-owned files (secrets.cfg) on a re-run.
# No etlded is started here (that is the manual local test in the README).

set -uo pipefail

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0
failed=0

ok()   { echo "ok   - $*"; pass=$((pass + 1)); }
bad()  { echo "FAIL - $*"; failed=$((failed + 1)); }
check() { local d="$1"; shift; if "$@" >"$TMP/out" 2>&1; then ok "$d"; else bad "$d"; sed 's/^/       /' "$TMP/out"; fi; }
check_fails() { local d="$1"; shift; if "$@" >"$TMP/out" 2>&1; then bad "$d (unexpectedly succeeded)"; else ok "$d"; fi; }

STOCK_MAPS="oasis battery goldrush radar railgun fueldump"
# The one-mode servers: instance name = value of SERVER_PROFILE in the egg.
MODE_INSTANCES="hns gungame oitc zombie trickjump lms duel freezetag juggernaut blueprint crazy"

# --- 1. syntax -------------------------------------------------------------
for s in "$PKG_DIR"/scripts/*.sh "$PKG_DIR"/tools/*.sh "$PKG_DIR"/tests/*.sh; do
    check "bash -n ${s#"$PKG_DIR"/}" bash -n "$s"
done
if command -v shellcheck >/dev/null 2>&1; then
    check "shellcheck scripts" shellcheck -x "$PKG_DIR"/scripts/*.sh "$PKG_DIR"/tools/*.sh "$PKG_DIR"/tests/*.sh
else
    echo "skip - shellcheck not installed"
fi

# --- 2. generated profiles up to date --------------------------------------
if "${VG_PYTHON:-python3}" -c 'import vanguard_config_builder' >/dev/null 2>&1; then
    check "profile.cfg files match the config-builder profiles" "$PKG_DIR/tools/build-configs.sh" --check
elif [ "${VG_REQUIRE_CB:-0}" = 1 ]; then
    bad "config builder required (VG_REQUIRE_CB=1) but not found"
else
    echo "skip - config builder not installed (profile.cfg not compared)"
fi

# --- 3. shipped package refuses to start ----------------------------------
"$PKG_DIR/scripts/install.sh" --no-system --root "$TMP/pristine" >/dev/null
for inst in cup fun insanity; do
    check_fails "check-secrets refuses shipped $inst (placeholders)" \
        "$PKG_DIR/scripts/check-secrets.sh" "$TMP/pristine/$inst"
done
mkdir -p "$TMP/etl/etmain"
printf '#!/bin/sh\nexit 0\n' > "$TMP/etl/etlded.x86_64"; chmod +x "$TMP/etl/etlded.x86_64"
: > "$TMP/etl/etmain/pak0.pk3"
VG_ETL_DIR="$TMP/etl" VG_OFFICIAL_ROOT="$TMP/pristine" "$PKG_DIR/scripts/run.sh" cup >/dev/null 2>&1
rc=$?
[ "$rc" = 78 ] && ok "run.sh exits 78 with placeholders" || bad "run.sh exit code $rc, expected 78"
VG_ETL_DIR="$TMP/etl" VG_OFFICIAL_ROOT="$TMP/pristine" "$PKG_DIR/scripts/run.sh" ../cup >/dev/null 2>&1
rc=$?
[ "$rc" = 2 ] && ok "run.sh refuses a path-like instance name" || bad "run.sh '../cup' exit code $rc, expected 2"

# --- 4. secrets rules -------------------------------------------------------
# write_secrets DIR RCON REF SC PRIV: a secrets.cfg with these values.
write_secrets() {
    cat > "$1/vanguard/secrets.cfg" <<EOF
// test secrets (CHANGE_ME in a comment must not count)
set rconpassword "$2"
set refereePassword "$3"
set shoutcastPassword "$4"
set sv_privatePassword "$5"
EOF
}
cp -r "$TMP/pristine/cup" "$TMP/good"
write_secrets "$TMP/good" "rcon-test-0123456" "referee-123" "shoutcast-123" "private-123"
check "check-secrets accepts good secrets" "$PKG_DIR/scripts/check-secrets.sh" "$TMP/good"
VG_ETL_DIR="$TMP/etl" VG_OFFICIAL_ROOT="$TMP" "$PKG_DIR/scripts/run.sh" good >/dev/null 2>&1
rc=$?
[ "$rc" = 0 ] && ok "run.sh starts (stub engine) once the secrets are set" || bad "run.sh exit code $rc with good secrets"
cp -r "$TMP/good" "$TMP/s"
write_secrets "$TMP/s" "short" "referee-123" "shoutcast-123" "private-123"
check_fails "check-secrets refuses a short rconpassword" "$PKG_DIR/scripts/check-secrets.sh" "$TMP/s"
write_secrets "$TMP/s" "rcon-test-0123456" "referee-123" "shoutcast-123" "rcon-test-0123456"
check_fails "check-secrets refuses rconpassword reused as private password" "$PKG_DIR/scripts/check-secrets.sh" "$TMP/s"
write_secrets "$TMP/s" "rcon-test-0123456" "ref;quit-123" "shoutcast-123" "private-123"
check_fails "check-secrets refuses ';' in a password" "$PKG_DIR/scripts/check-secrets.sh" "$TMP/s"
write_secrets "$TMP/s" "rcon-test-0123456" "" "shoutcast-123" "private-123"
check_fails "check-secrets refuses an empty password" "$PKG_DIR/scripts/check-secrets.sh" "$TMP/s"
write_secrets "$TMP/s" "rcon-test-0123456" "referee-123" "shoutcast-123" "private-123"

# --- 5. rotations and sidecars ----------------------------------------------
for inst in cup fun insanity; do
    maps="$(sed -n -E 's/^set d[0-9]+ "map ([A-Za-z0-9_]+) .*/\1/p' "$PKG_DIR/instances/$inst/mapcycle.cfg")"
    [ -n "$maps" ] || bad "$inst: no maps found in mapcycle.cfg"
    for m in $maps; do
        case " $STOCK_MAPS " in *" $m "*) ;; *) bad "$inst: map $m is not a stock pak0 map" ;; esac
        if [ "$inst" = insanity ] && [ ! -f "$PKG_DIR/instances/insanity/maps/$m.vgfun" ]; then
            bad "insanity: map $m has no maps/$m.vgfun"
        fi
    done
    tail -n 1 "$PKG_DIR/instances/$inst/mapcycle.cfg" | grep -qx 'vstr d1' \
        && ok "$inst: rotation of stock maps, ends with vstr d1" || bad "$inst: mapcycle.cfg must end with 'vstr d1'"
done
# The mod's whitelist (vanguard docs/VG_FUN_MODE.md "Which keys are
# allowed"): vg_fun_* keys except vg_fun, vg_fun_mapsettings,
# vg_fun_tyranny*, vg_fun_sprees_sound_*; values 1..31 of [A-Za-z0-9.+-].
# Weapon wars: only the modes on mod main.
# Every instance's sidecars (insanity: one per rotation map; fun:
# adlernest_hns), not only insanity: a typo in any of them would only
# show up as a "VG_FunMap: ... ignored" line on the live server.
for f in "$PKG_DIR"/instances/*/maps/*.vgfun; do
    errs="$(awk '
        { sub(/(#|\/\/).*/, "") }
        NF == 0 { next }
        {
            k = tolower($1); v = $2; gsub(/"/, "", v)
            if (k !~ /^vg_fun_/ || k == "vg_fun_mapsettings" || k ~ /^vg_fun_tyranny/ || k ~ /^vg_fun_sprees_sound_/)
                print "line " FNR ": key " k " is not map-settable"
            if (v !~ /^[A-Za-z0-9.+-]+$/ || length(v) > 31)
                print "line " FNR ": bad value " v
            if (k == "vg_fun_weaponwar" && v !~ /^(panzer|sniper|rifle|knife|off)$/)
                print "line " FNR ": weapon war " v " is not on mod main"
        }' "$f")"
    [ -z "$errs" ] && ok "sidecar $(basename "$f") uses legal keys/values" || bad "sidecar $(basename "$f"): $errs"
    [ "$(wc -c < "$f")" -le 8192 ] || bad "sidecar $(basename "$f") is larger than the 8 KB limit"
done

# fun: the Hide & Seek map turns Hide 'n Seek on through its sidecar
# (the mod's "for mappers" path), and only there - the fun profile itself
# must keep it off, or every rotation map would become Hide 'n Seek.
f="$PKG_DIR/instances/fun/maps/adlernest_hns.vgfun"
if [ -f "$f" ] && grep -Eq '^vg_fun_hns[[:space:]]+1([[:space:]]|$)' "$f"; then
    ok "fun: adlernest_hns.vgfun turns Hide 'n Seek on"
else
    bad "fun: instances/fun/maps/adlernest_hns.vgfun missing or without vg_fun_hns 1"
fi
# Mod v0.22.0 map time per game mode: vg_fun_hns_maptime 0 (its default)
# lets vg_fun_hns_maxrounds end the map. A Hide 'n Seek sidecar with
# maxrounds 0 and maptime 0 (or unset = default 0) would never end the
# map; the mod then falls back to the timelimit and warns the admins on
# every load of that map. Catch it here instead of on the live server.
for f in "$PKG_DIR"/instances/*/maps/*.vgfun; do
    grep -Eq '^vg_fun_hns[[:space:]]+1([[:space:]]|$)' "$f" || continue
    rounds="$(awk 'tolower($1) == "vg_fun_hns_maxrounds" { v = $2 } END { print (v == "" ? 8 : v) }' "$f")"
    mtime="$(awk 'tolower($1) == "vg_fun_hns_maptime" { v = $2 } END { print (v == "" ? 0 : v) }' "$f")"
    if [ "$rounds" = 0 ] && [ "$mtime" = 0 ]; then
        bad "sidecar $(basename "$f"): Hide 'n Seek with vg_fun_hns_maxrounds 0 and vg_fun_hns_maptime 0 never ends the map"
    else
        ok "sidecar $(basename "$f"): Hide 'n Seek has an end (maxrounds $rounds, maptime $mtime)"
    fi
done
if grep -Eq '^set[a]?[[:space:]]+vg_fun_hns[[:space:]]+"?1"?' "$PKG_DIR/instances/fun/profile.cfg"; then
    bad "fun: profile.cfg turns vg_fun_hns on for every map"
else
    ok "fun: profile keeps Hide 'n Seek off outside its map"
fi
# Mod v0.18.0 game-mode framework: "vg_mode hns" in the server config is
# the new way to say the same thing (every map plays Hide 'n Seek), so a
# profile must not set it either. The sidecar above keeps "vg_fun_hns 1"
# on purpose: older mods do not know vg_mode, and v0.18.0 reads the old
# switch as the mode hns (precedence rule "map legacy switch").
if grep -Eq '^set[a]?[[:space:]]+vg_mode[[:space:]]+"?hns"?' "$PKG_DIR/instances/fun/profile.cfg"; then
    bad "fun: profile.cfg sets vg_mode hns for every map"
else
    ok "fun: profile does not select the game mode hns for every map"
fi
# Owner request 2026-12-08: the fun server (and insanity, which extends
# it) lets players vote One in the Chamber. Since mod v0.22.0 the mode is
# built in, so the profiles load NO Lua script any more: the old
# lua_modules "lua/modes/example_oitc.lua" line must not come back (the
# example now registers "oitc-teams", a mode nobody may vote here).
# Checked on the rendered profile.cfg, because that is what the server
# execs: vg_vote_modes must allow "oitc" (a list that left it out would
# hide the mode, callvote refuses modes not on the list), and no
# instance - cup, fun or insanity - may set a non-empty lua_modules.
for inst in fun insanity; do
    if grep -Eq '^set[a]?[[:space:]]+vg_vote_modes[[:space:]]+"([^"]*[ ,])?oitc([ ,][^"]*)?"' "$PKG_DIR/instances/$inst/profile.cfg"; then
        ok "$inst: vg_vote_modes allows oitc"
    else
        bad "$inst: vg_vote_modes does not allow oitc"
    fi
done
for inst in cup fun insanity; do
    if grep -Eq '^set[a]?[[:space:]]+lua_modules[[:space:]]+"[^"]' "$PKG_DIR/instances/$inst/profile.cfg"; then
        bad "$inst: profile.cfg loads Lua modules"
    else
        ok "$inst: profile loads no Lua modules"
    fi
done

# --- 5b. one-mode instances --------------------------------------------------
# These servers are set up by naming the profile only, so everything that an
# owner would otherwise type into the panel must be right in the files.
# cvar INSTANCE NAME: the value profile.cfg gives a cvar.
cvar() { sed -n -E "s/^seta? $2 \"(.*)\"$/\1/p" "$PKG_DIR/instances/$1/profile.cfg"; }
for inst in $MODE_INSTANCES; do
    d="$PKG_DIR/instances/$inst"
    want="$inst"; [ "$inst" = crazy ] && want=none      # crazy = normal game + madness
    [ "$(cvar "$inst" vg_mode)" = "$want" ] && ok "$inst: profile selects vg_mode $want" || bad "$inst: vg_mode is '$(cvar "$inst" vg_mode)', expected $want"
    # Otherwise a vote or a map's own file turns the server into another one.
    [ "$(cvar "$inst" vg_vote_allow_mode)$(cvar "$inst" vg_fun_mapsettings)" = 00 ] \
        && ok "$inst: no mode votes, no per-map mode switch" || bad "$inst: vg_vote_allow_mode / vg_fun_mapsettings must be 0"
    case "$(cvar "$inst" sv_hostname)" in
        '^7Vanguard^1Mod ^7| '*) ok "$inst: has its own server name" ;;
        *) bad "$inst: sv_hostname missing or wrong" ;;
    esac
    grep -q 'Official Fun' "$d"/*.cfg && bad "$inst: files still name the fun server" || true

    # The join password belongs to secrets.cfg (panel: SERVER_PASSWORD). A
    # profile that set it, even to "", could open a server that is still closed.
    if grep -rqiE '^[^/#]*(g_password|sv_privatePassword|rconpassword)' "$d"/{profile,server,mapcycle}.cfg "$PKG_DIR/common/local.cfg" \
            || { [ -d "$d/rotation" ] && grep -rqiE '^[^/#]*password' "$d/rotation"; }; then
        bad "$inst: a package file sets a password cvar"
    else
        ok "$inst: no package file sets a password cvar"
    fi

    # Bots: the panel fields stay empty, so the count must be here; more bots
    # than slots would lock every human out.
    mb="$(sed -n -E 's/^MaxBots[ ]*= ([0-9]+)$/\1/p' "$d/omni-bot.cfg")"
    if [ "$inst" = trickjump ]; then
        [ "$mb" = 0 ] && [ "$(cvar "$inst" omnibot_enable)" = 0 ] && ok "$inst: no bots" || bad "$inst: bots must be off"
    else
        [ "${mb:-0}" -ge 2 ] && [ "$mb" -lt "$(cvar "$inst" sv_maxclients)" ] && [ "$(cvar "$inst" omnibot_enable)" = 1 ] \
            && ok "$inst: bots fill up to $mb of $(cvar "$inst" sv_maxclients) slots" || bad "$inst: bot count '$mb' does not fit"
    fi

    # Rotation: every map is a stock map or has its pk3 in fastdl-maps.txt (a
    # missing map makes the server repeat the current one), and the list
    # names nothing the rotation does not use. The chain d1 -> d2 ... -> d1
    # must be closed, or the server stays on its last map.
    errs="$(awk -v stock="$STOCK_MAPS" '
        BEGIN { n = split(stock, a, " "); for (i = 1; i <= n; i++) st[a[i]] = 1 }
        { sub(/\r$/, "") }
        FNR == NR {
            if ($0 ~ /^#/ || NF == 0) next
            if (NF != 2 || $2 !~ /^[A-Za-z0-9_+-][A-Za-z0-9_.+-]*[.]pk3$/) print "bad line in fastdl-maps.txt: " $0
            have[$1] = 1; next
        }
        /^set d[0-9]+ / {
            c++; m = $4; used[m] = 1
            if ($2 != "d" c) print "entry " c " is " $2
            last = $NF; sub(/"$/, "", last); if (last != "d" (c + 1)) tail = last; else tail = ""
            if (!(m in st) && !(m in have)) print "map " m " is neither stock nor in fastdl-maps.txt"
        }
        END {
            if (!c) print "no maps"
            if (tail != "d1") print "the last entry does not lead back to d1"
            for (m in have) if (!(m in used)) print "fastdl-maps.txt names " m ", which is not in the rotation"
        }' "$d/fastdl-maps.txt" "$d/mapcycle.cfg")"
    [ -z "$errs" ] && ok "$inst: rotation closed, every custom map has its pk3" || bad "$inst: $errs"
    tail -n 1 "$d/mapcycle.cfg" | grep -qx 'vstr d1' || bad "$inst: mapcycle.cfg must end with 'vstr d1'"
done
# crazy: each per-map file belongs to a rotation map and is lower case (the
# game asks for the lower case name), and default.cfg takes back everything a
# per-map file sets - otherwise one map's rockets still fly on the next.
d="$PKG_DIR/instances/crazy"
[ "$(cvar crazy g_mapConfigs)" = rotation ] && ok "crazy: g_mapConfigs points to rotation/" || bad "crazy: g_mapConfigs is not 'rotation'"
errs=""
lower="$(sed -n -E 's/^set d[0-9]+ "map ([^ ]+) .*/\1/p' "$d/mapcycle.cfg" | tr '[:upper:]' '[:lower:]')"
for m in $lower; do [ -f "$d/rotation/$m.cfg" ] || errs="$errs no rotation/$m.cfg;"; done
for f in "$d"/rotation/*.cfg; do
    b="$(basename "$f" .cfg)"
    case "$b" in default|TEMPLATE) ;; *) grep -qx -- "$b" <<<"$lower" || errs="$errs $b.cfg has no map in the rotation;" ;; esac
    while read -r c; do
        grep -q "^set $c " "$d/rotation/default.cfg" || errs="$errs $b.cfg sets $c, default.cfg does not reset it;"
    done < <(sed -n -E 's,^(//)?set ([a-z0-9_]+) .*,\2,p' "$f")
done
[ -z "$errs" ] && ok "crazy: per-map files complete, default.cfg resets all of them" || bad "crazy:$errs"
# Nobody but crazy has per-map rules.
for inst in $MODE_INSTANCES; do
    [ "$inst" = crazy ] || [ ! -e "$PKG_DIR/instances/$inst/rotation" ] || bad "$inst: unexpected rotation/ folder"
done
# Every instance installs on a systemd host too, and stays refused until its
# placeholder passwords are replaced (same rule as cup, fun, insanity).
"$PKG_DIR/scripts/install.sh" --no-system --root "$TMP/modes" --instances "$MODE_INSTANCES" >/dev/null \
    && ok "install.sh lays out the one-mode instances" || bad "install.sh fails for the one-mode instances"
for inst in $MODE_INSTANCES; do
    check_fails "check-secrets refuses shipped $inst (placeholders)" "$PKG_DIR/scripts/check-secrets.sh" "$TMP/modes/$inst"
done
[ -f "$TMP/modes/crazy/vanguard/rotation/default.cfg" ] && ok "install.sh copies crazy's rotation/" || bad "install.sh did not copy rotation/"
ports="$(sed -n 's/^VG_PORT=//p' "$PKG_DIR"/instances/*/instance.env | sort)"
[ "$ports" = "$(sort -u <<<"$ports")" ] && ok "every instance has its own default port" || bad "two instances share a port"

# --- 6. install.sh ----------------------------------------------------------
"$PKG_DIR/scripts/install.sh" --destdir "$TMP/dest" >/dev/null 2>&1
rc=$?
[ "$rc" = 0 ] && ok "install.sh --destdir succeeds" || bad "install.sh --destdir exit code $rc"
if grep -rl '@[A-Z_]*@' "$TMP/dest/etc" >/dev/null 2>&1; then
    bad "rendered system files still contain @...@ placeholders"
else
    ok "rendered systemd/logrotate/default files have no @...@ left"
fi
grep -q '^ExecStart=/.*/scripts/run.sh %i$' "$TMP/dest/etc/systemd/system/vanguard-official@.service" \
    && ok "unit ExecStart points at run.sh" || bad "unit ExecStart wrong"
# Match stats shipper unit (server-tools/stats-shipper): bound to the
# server unit, key only as a root-owned credential, never on the command
# line, and it reads the instance's own games.log.
su="$TMP/dest/etc/systemd/system/vanguard-stats@.service"
if [ -f "$su" ]; then
    ok "vanguard-stats@.service rendered"
    grep -q '^BindsTo=vanguard-official@%i.service$' "$su" && grep -q '^PartOf=vanguard-official@%i.service$' "$su" \
        && ok "stats unit stops and restarts with its server" || bad "stats unit not bound to vanguard-official@%i"
    grep -q '^ConditionPathExists=/etc/vanguard-official/%i.stats-key$' "$su" \
        && ok "stats unit only runs with a key file" || bad "stats unit has no key-file condition"
    grep -q '^LoadCredential=stats-key:/etc/vanguard-official/%i.stats-key$' "$su" && grep -q -- '-key-file %d/stats-key' "$su" \
        && ok "stats key passed as systemd credential" || bad "stats key not passed as credential"
    grep -q -- '-log /srv/vanguard-official/%i/vanguard/games.log' "$su" \
        && ok "stats unit tails the instance games.log" || bad "stats unit log path wrong"
    grep -qi 'vgm_' "$su" && bad "stats unit contains a key" || ok "stats unit holds no key"
else
    bad "vanguard-stats@.service not rendered"
fi
grep -q '^VG_STATS_URL=https://vanguardmod.com$' "$TMP/dest/etc/default/vanguard-official" \
    && ok "defaults name the stats URL" || bad "VG_STATS_URL missing in defaults"
sec="$TMP/dest/srv/vanguard-official/cup/vanguard/secrets.cfg"
[ "$(stat -c %a "$sec")" = 600 ] && ok "secrets.cfg installed with mode 0600" || bad "secrets.cfg mode $(stat -c %a "$sec")"
echo 'set rconpassword "kept-by-admin-123"' >> "$sec"
"$PKG_DIR/scripts/install.sh" --destdir "$TMP/dest" >/dev/null 2>&1
grep -q 'kept-by-admin-123' "$sec" && ok "re-running install.sh keeps admin-owned secrets.cfg" \
    || bad "install.sh overwrote secrets.cfg"

# Server banners (mod v0.16.0): every instance gets its own file, it is
# admin-owned (kept on a re-run), every banner has a German text, and
# the only addresses are our own (vanguardmod.com, the community Discord
# from the vanguard docs) - no invented URLs.
for inst in cup fun insanity; do
    bf="$TMP/dest/srv/vanguard-official/$inst/vanguard/vg_banners.cfg"
    if [ -f "$bf" ]; then
        ok "$inst: vg_banners.cfg installed"
        head -1 "$bf" | grep -qx '# vg_banners 1' && ok "$inst: banners file has the version line" \
            || bad "$inst: banners file without '# vg_banners 1'"
        nb=$(grep -c '^\[banner\]$' "$bf"); nt=$(grep -c '^text = ' "$bf"); nd=$(grep -c '^text_de = .' "$bf")
        [ "$nb" -ge 1 ] && [ "$nb" = "$nt" ] && [ "$nb" = "$nd" ] && ok "$inst: $nb banners, each with English and German text" \
            || bad "$inst: banners $nb, texts $nt, German texts $nd"
        # colour codes (^3) stripped first, they would glue onto the name
        # the only allowed addresses: our site and its /discord redirect.
        # Banners never carry a raw discord.gg invite: the website's
        # VGM_DISCORD_INVITE is the one place the invite lives, so a new
        # invite needs no banner edit on any server (owner, 2026-12-06).
        if sed 's/\^.//g' "$bf" | grep -oE '[a-z0-9.-]+\.(com|gg|net|org|de)(/[A-Za-z0-9]+)?' | grep -vxE 'vanguardmod\.com(/discord)?' | grep -q .; then
            bad "$inst: banners name an address that is not ours"
        else
            ok "$inst: banners name only vanguardmod.com / the community Discord"
        fi
        grep -q '^position = \(chat\|center\|top\|popup\|console\)$' "$bf" && ! grep '^position = ' "$bf" | grep -qvE '= (chat|center|top|popup|console)$' \
            && ok "$inst: every banner position is valid" || bad "$inst: unknown banner position"
    else
        bad "$inst: vg_banners.cfg not installed"
    fi
done
grep -q '^text = ' "$TMP/dest/srv/vanguard-official/cup/vanguard/vg_banners.cfg" && \
    ! grep -q 'vg_funinfo' "$TMP/dest/srv/vanguard-official/cup/vanguard/vg_banners.cfg" \
    && ok "cup banners have no fun-mode hint" || bad "cup banners mention /vg_funinfo"
bfun="$TMP/dest/srv/vanguard-official/fun/vanguard/vg_banners.cfg"
echo '# edited in game' >> "$bfun"
"$PKG_DIR/scripts/install.sh" --destdir "$TMP/dest" >/dev/null 2>&1
grep -q '^# edited in game$' "$bfun" && ok "re-running install.sh keeps admin-edited vg_banners.cfg" \
    || bad "install.sh overwrote vg_banners.cfg"
# The owner level of the shared levels file has the level editor
# (mod v0.16.0: leveledit is not part of "*").
awk '/^\[level\]/{l=""} /^level *= *5$/{l=5} l==5 && /^flags *=/{print}' "$PKG_DIR/common/vg_adminlevels.cfg" | grep -q 'leveledit' \
    && ok "level 5 of common/vg_adminlevels.cfg has leveledit" || bad "level 5 lacks leveledit"
for lv in 0 1 2 3 4; do
    awk -v want="$lv" '/^\[level\]/{l=""} $0 ~ "^level *= *"want"$"{l=want} l==want && /^flags *=/{print}' "$PKG_DIR/common/vg_adminlevels.cfg" | grep -q 'leveledit' \
        && bad "level $lv has leveledit" || true
done
ok "levels 0-4 of common/vg_adminlevels.cfg have no leveledit"

echo
echo "$pass passed, $failed failed"
[ "$failed" -eq 0 ]
