# Changelog — official-servers

All notable changes to the official VanguardMod server package are
documented here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Not released as a tool archive yet: hosts use a checkout of `main`
(README "Install"); `VERSION` names the package state.

## [Unreleased]

### Changed

- 1v1 Duel server: `battery` and `railgun` left the rotation. In the two-day
  test before the launch the bots hardly ever met there (1 to 2 kills per
  21-minute map, no match won). Five small duel maps remain. / 1v1-Duel-Server:
  `battery` und `railgun` sind aus der Map-Liste genommen, dort haben sich die
  Spieler kaum getroffen. Es bleiben fünf kleine Duell-Maps.

- The tests of this package (`tests/run_tests.sh`) now run in CI for every
  pull request that touches the package or the config builder, so a profile
  that does not render can no longer be merged with green checks. / Die Tests
  dieses Pakets laufen jetzt bei jedem Pull Request automatisch mit.

- Players on the Fun server can now vote for all ten game modes; Juggernaut,
  Freeze Tag and Blueprint were missing in `vg_vote_modes`. / Auf dem
  Fun-Server kann jetzt über alle zehn Spielmodi abgestimmt werden.

### Fixed

- Guided rockets switched on by an admin on the Fun server survived a
  restart; official-fun now resets `vg_fun_rocket_guided` to 0 like the other
  chaos switches. / Vom Admin eingeschaltete Lenkraketen überlebten auf dem
  Fun-Server einen Neustart; das Profil setzt sie jetzt wie die anderen
  Chaos-Schalter zurück.
- A game mode picked by an admin or a vote on the Fun server stayed on
  forever, even after a restart. official-fun now sets `vg_mode ""`, so every
  start begins with the normal game; votes and `!mode` work as before. / Ein
  per Admin oder Abstimmung gewählter Modus blieb auf dem Fun-Server auch
  nach Neustarts an; jetzt beginnt jeder Start mit dem normalen Spiel.
- Maps with a tied score ran into endless overtime when only bots were
  playing (Crazy: 2tanks and purefrag, for hours). The profiles
  official-crazy and official-fun now set `vg_tie_limit 10` (mod v0.25.2):
  10 minutes after the timelimit the map ends as a draw. / Maps mit
  Gleichstand liefen mit Bots endlos weiter; auf Crazy und Fun endet eine
  Map jetzt 10 Minuten nach dem Zeitlimit unentschieden.
- Bots changed sides two seconds after each round start on the Hide 'n Seek
  and Zombie servers (4 seekers became 2) from the second map on: Omni-bot
  read `BalanceTeams = 1` from its file again at every map start.
  `omni-bot.cfg` of the instances hns, zombie, oitc and duel now has
  `BalanceTeams = 0`, because these modes set the teams themselves. / Bots
  wechselten auf den Servern Hide 'n Seek und Zombie ab der zweiten Map zwei
  Sekunden nach Rundenstart die Seite; in den vier Modi, die ihre Teams
  selbst setzen, ist der Omni-bot-Ausgleich jetzt aus.
- Players who had to download the next map hung at "0 bytes" after a map
  change on every server with `g_warmup 0`: the mod restarted the map one
  second after loading it and the download request got lost. `server.cfg` of
  every instance except cup (its profile has 60) now sets `g_warmup 15`, a
  15 s countdown without waiting for players. / Wer die nächste Map laden
  musste, blieb nach dem Mapwechsel bei „0 bytes“ hängen; alle Server außer
  Cup haben jetzt 15 s Countdown.

### Changed

- `profile.cfg` of cup, fun and insanity no longer sets `vanguard_dev` and
  `vanguard_hitbox_debug`: mod v0.25.0 removed both cvars. / Zwei Cvars, die
  es seit Mod v0.25.0 nicht mehr gibt, sind aus den Profilen entfernt.
- README (EN + DE): the systemd setup must also install the new
  [banlist](../banlist/) timer per instance, because the mod enforces the
  global ban list only from a file on disk and nothing else puts it there
  outside the Pterodactyl egg. / README (EN + DE): der systemd-Aufbau
  braucht pro Instanz auch den neuen banlist-Timer, weil die Mod die
  globale Bannliste nur aus einer Datei auf der Platte durchsetzt.
- FastDL URL for the game is now **`http://dl.vanguardmod.com`** (README
  EN + DE, `common/local.cfg` example): ET 2.60b clients have no TLS
  (libcurl 7.12.2 without SSL) and follow no redirects, so with https they
  fell back to the slow UDP download or, with `sv_wwwDlDisconnected 1`,
  got an error. The maps.txt fetch example for systemd hosts keeps https
  (curl). / FastDL-URL für das Spiel ist jetzt **`http://dl.vanguardmod.com`**
  (README EN + DE, Beispiel in `common/local.cfg`): ET-2.60b-Clients haben
  kein TLS und folgen keinen Weiterleitungen; mit https fielen sie auf den
  langsamen UDP-Download zurück oder bekamen mit `sv_wwwDlDisconnected 1`
  eine Fehlermeldung.
- `profiles/official-fun.yaml`: comments name the real mod releases
  (trip mine in the engineer's limbo loadout since mod v0.16.0, seeker
  pistol default since mod v0.19.3) instead of "the release after v0.x";
  no setting changed.
- README (EN + DE): the stats-shipper install example uses
  `stats-shipper-v0.2.0` (game-mode results and per-player mode stats).
- One in the Chamber is built in (needs mod v0.22.0 or later):
  `official-fun` (and with it `official-insanity`) no longer sets
  `lua_modules "lua/modes/example_oitc.lua"`, because the mod ships the
  mode `oitc` itself and the Lua example now registers `oitc-teams`
  instead. `vg_vote_modes` keeps `oitc`. No `vg_lua_oitc_*` cvar was
  set, so nothing else is dropped. Tests: fun and insanity still allow
  `oitc`, no instance loads Lua. `profile.cfg` files regenerated;
  README EN + DE.
- Engine anti-wallhack box on the fun server (owner decision
  2026-12-13, tested on the official fun server): `official-fun` sets
  `sv_wh_bbox_horz 36` and `sv_wh_bbox_vert 68` next to its
  `sv_wh_active 1`. The engine's default box (60 x 100) is bigger than
  a player, so players the client could see were hidden, worst behind
  bunker slits (MG gunners on battery: 6.1 % -> 1.2 %; all players:
  battery 1.0 -> 0.5 %, oasis 1.0 -> 0.3 %, measured on ETLegacy
  2.86.2). `official-insanity` inherits it; `official-cup` keeps the
  default box until it is tested in cup play (comment only).
  `profile.cfg` of fun and insanity regenerated (`sv_wh_active` moved up
  because the `public` preset now sets it too). README EN + DE.

### Added

- Eleven one-mode instances for mod v0.25.0: `hns`, `gungame`, `oitc`,
  `zombie`, `trickjump`, `lms`, `duel`, `freezetag`, `juggernaut`,
  `blueprint` and `crazy`, with a common base profile
  (`official-mode-base`), their own bot counts and rotations with custom
  maps, the pk3 list `fastdl-maps.txt` and, for `crazy`, per-map rules in
  `rotation/`. `install.sh` copies `rotation/`; its default instances
  stay cup, fun and insanity, whose files are unchanged. README EN + DE. /
  Elf Ein-Modus-Instanzen für Mod v0.25.0 mit gemeinsamem Basisprofil,
  eigenen Bot-Zahlen und Rotationen mit Custom-Maps, der pk3-Liste
  `fastdl-maps.txt` und für `crazy` Regeln pro Map in `rotation/`.
  `install.sh` kopiert `rotation/`; Standard bleiben Cup, Fun und
  Insanity, deren Dateien unverändert sind.
- Tests: a Hide 'n Seek sidecar (`vg_fun_hns 1`) must have an end:
  `vg_fun_hns_maxrounds 0` together with `vg_fun_hns_maptime 0` (or
  unset, its default) fails, because mod v0.22.0 would fall back to the
  timelimit and warn the admins on every load of that map.

- Game modes on the fun servers (owner request 2026-12-08; needs mod
  v0.21.0 or later): `official-fun` (and with it `official-insanity`)
  loads the Lua example mode One in the Chamber
  (`lua_modules "lua/modes/example_oitc.lua"`, shipped with the mod)
  and sets `vg_vote_modes "hns gungame zombie trickjump lms duel oitc"`,
  so players can vote every built-in mode and `oitc`. The list is
  stated although `""` means all because the cvar is archived. No
  mode is forced on the rotation. Tests: fun and insanity load the
  script and allow `oitc`, cup loads no Lua. `profile.cfg` files
  regenerated; README EN + DE.

### Changed

- `adlernest_hns.vgfun` follows the map time per game mode of mod
  v0.22.0: `vg_fun_hns_maxrounds` `0` -> `8` and `vg_fun_hns_maptime 0`
  written out (both the new mod defaults). With `0` rounds the new
  default `maptime 0` would have no end; the mod would keep the map's
  timelimit and warn the admins on every load. Now 8 rounds (about 30 to
  50 minutes, both teams seek 4 times) end the map instead of its
  timelimit. Older mods ignore the unknown `vg_fun_hns_maptime` key with
  one log line and end the map after 8 rounds or the timelimit. README
  EN + DE.

- Hide 'n Seek loadouts stated explicitly (owner 2026-12-07, player
  feedback): `official-fun` (and with it `official-insanity`) sets
  `vg_fun_hns_hider_weapon knife` and `vg_fun_hns_seeker_weapon pistol`,
  and so does `instances/fun/maps/adlernest_hns.vgfun`. Seekers hunt with
  a Luger / Colt + knife (no grenades, class tools kept) instead of their
  class weapons. `pistol` is the mod default since v0.19.3; written out
  because older mods still default the seekers to
  `class` and the cvars are archived. Hide 'n Seek itself stays off in
  the profiles; `profile.cfg` files regenerated.
- Comments name mod v0.19.3 instead of "the release after v0.19.2"
  (`adlernest_hns.vgfun`; comments only).

### Added

- Tests: the fun profile must not set `vg_mode hns` either (mod v0.18.0
  game-mode framework; it would make every rotation map Hide 'n Seek,
  like `vg_fun_hns 1`). `adlernest_hns.vgfun` keeps `vg_fun_hns 1` on
  purpose: older mods do not know `vg_mode`, and v0.18.0 reads the old
  switch as the mode `hns`.
- `official-fun`: map sidecar `instances/fun/maps/adlernest_hns.vgfun`.
  When adlernest_hns (the Hide & Seek edition of Adlernest, pk3 on
  FastDL) is loaded on the fun server (`!map`, vote), Hide 'n Seek runs
  on that map only: `vg_fun_hns 1`, 60 s hiding, 300 s seeking, two
  seekers per round, bots always seek, infection on, taunt with sound and
  radar ping, no weapon war. The next map is a normal fun map again
  (sidecar values are per-map overrides, no cvar is written). The map is
  **not** added to the rotation, which stays the six stock maps (no
  download, no licence question; the tests enforce it). Bot waypoints for
  the map ship with mod v0.17.1 (vanguard PR #131, in the server ZIP);
  with v0.17.0 and older the bots on this map stand still. The package tests now
  check the sidecars of every instance, not only insanity, and that the
  fun profile itself keeps `vg_fun_hns` off.

### Changed

- README (EN+DE) "Import or update the egg": an installed egg is updated
  with **Update Egg, never Import Egg** (an import adds a second egg),
  then each server is reinstalled; mod v0.16.0 and later need egg v1.3.1
  or newer (v1.2.0 and v1.3.0 cannot install in the panel).
- Discord link in the intermission banner of `official-cup`,
  `official-fun` and `official-insanity` (`vg_banners.cfg`) is now
  `vanguardmod.com/discord`: the website forwards it to the current
  invite (set once in the site's `VGM_DISCORD_INVITE`), so a new invite
  never needs a banner change again. The package tests reject a raw
  `discord.gg` address in the banners. `install.sh`
  copies `vg_banners.cfg` only when an instance has none yet, so a
  running server keeps the old text: change it in-game with `!banner`
  (or the admin menu's BANNERS page) or copy the file over by hand.
- `official-fun`: trip mines ON (`vg_fun_tripmines 1`, owner decision
  2026-12-06). Engineers carry the trip mine next to their landmines
  (same weapon key; since mod v0.16.0 it is also listed in the
  limbo loadout and engineer-only). On v0.15.0 it already
  works through the landmine key / `vg_tripmine`. `official-insanity`
  inherits 1 as its base; every insanity map still sets the key in its
  sidecar, so the per-map behaviour is unchanged. `profile.cfg` files
  re-rendered.
- FastDL for systemd servers (README "FastDL", `common/local.cfg`):
  `sv_wwwDlDisconnected 1` instead of `0`. With `0` a player who
  downloaded the 20+ MB mod pk3 while bots played was dropped with
  "CL_GetServerCommand: a reliable command was cycled out" (more than
  256 queued server commands); with `1` he disconnects for the download
  and reconnects. Same change as the Pterodactyl egg v1.3.0.
- `common/vg_adminlevels.cfg`: level 5 gets `leveledit` (mod v0.16.0
  level editor; not part of `*`), tested offline.

### Added

- Server banners (mod v0.16.0): `instances/<x>/vg_banners.cfg` per
  instance (English + German texts; vanguardmod.com, the community
  Discord, `!help`, `/vg_funinfo` on fun/insanity only), installed by
  `install.sh` only when missing (admin-owned: the mod rewrites it on
  `!banner`); README (EN + DE) and offline tests.
- Profiles: persistent player progress (needs mod v0.15.0, which
  ships SQLite in the release builds). `official-fun` (and with it
  `official-insanity`) sets `g_xpSaver 15` (save/restore by GUID, keep
  over map_restart, never reset, duplicate GUID drops the old client)
  and `g_xpSaverMaxAge 0` (keep forever, long-term ranks), plus
  `g_prestige 1` and `g_skillRating "2"` stated explicitly.
  `official-cup` states `g_xpSaver 0` (every match starts at 0 XP) and
  keeps the upstream prestige/rating defaults (not updated in
  stopwatch). The data lives in the mod's own `vanguard/vg_progress.db`,
  not in the engine's `etl.db`. README (EN + DE) explains location,
  backup and wipe. `profile.cfg` files re-rendered.
- Match stats: `systemd/vanguard-stats@.service` runs the server-tools
  `stats-shipper` next to an instance (BindsTo/PartOf its
  `vanguard-official@` unit, starts only when
  `/etc/vanguard-official/<instance>.stats-key` exists, key passed as a
  systemd credential), installed by `install.sh`; `VG_STATS_URL` in
  `/etc/default/vanguard-official`; README section "Match stats" (EN +
  DE); offline tests for the unit.

- Trip mines (mod v0.15.0): the insanity server turns them on for
  railgun and fueldump (the two maps without a weapon war; a war
  refuses them anyway) via the map sidecars, which now list ten
  rotating keys; the fun server keeps `vg_fun_tripmines 0` explicitly
  (archived cvar). Older mod versions ignore the unknown sidecar key
  with a log line.

- README (EN + DE), Pterodactyl settings: `AUTO_UPDATE` = `1` (egg
  v1.1.0): mod and profile update on every restart, with a daily panel
  schedule restart as the recommended way to stay current.

- README (EN + DE): section "FastDL (fast downloads)": the web space
  `https://dl.vanguardmod.com` and its layout (`vanguard/`, `etmain/`,
  `etmain/maps.txt`), `FASTDL_URL` for the panel servers (egg v1.1.0+,
  automatic map sync at start), and for systemd servers the four cvars
  for `local.cfg` with the reasons for each value plus a checksum-verified
  shell loop that fetches the maps listed in `maps.txt`.
  `common/local.cfg` carries the same cvars as a commented example.
- README (EN + DE): section "Pterodactyl (panel)" with the exact panel
  settings for Official Cup, Fun and Insanity/War on the VanguardMod egg
  (egg-v1.0.1 or later): egg import/update and the Docker image line,
  core details, UDP allocation, CPU/memory/swap/disk/OOM killer, every
  service variable with its value or "empty = profile", first start
  (`Opening IP socket`, owner level 5), `local.cfg`, what a reinstall
  replaces and keeps, and website registration as official.
- Package for the three official servers, systemd variant: Official Cup
  (27960, 6v6 stopwatch, cup rules, no bots), Official Fun (27961, popular
  fun features, Omni-bots up to 12 players) and Official Insanity/War
  (27962, per-map weapon wars and insanity switches via
  `maps/<map>.vgfun`, Omni-bots up to 10 players); rotation of the six
  stock W:ET maps.
- Profiles `official-cup` / `official-fun` / `official-insanity` in the
  config builder's format, rendered and validated by
  `tools/build-configs.sh` (`tools/render_profile.py`); they set
  `g_customConfig ""` because ETLegacy's `defaultpublic.config`
  otherwise undoes server.cfg values at every map load (class limits,
  warmup, friendly fire).
- `install.sh` (instance layout, systemd template unit + target,
  logrotate, `/etc/default` file; never overwrites secrets, `local.cfg`,
  `instance.env`, admin levels), `run.sh` (one instance, private
  Omni-bot copy per bot instance), `check-secrets.sh` (refuses to start
  with `CHANGE_ME` placeholders or weak/reused passwords, exit 78),
  `update.sh` (stop all, `vanguard-update`, start all).
- Admin levels file (mod defaults + `bot` for level 3), README in
  English and German (requirements, install, secrets, website
  registration and "Official" flag, updates, reuse by other launchers),
  offline tests and CI workflow `official-servers-ci.yml`.
