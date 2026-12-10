# Changelog — stats-shipper

All notable changes to `vanguard-stats-shipper`. Format:
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Tags:
`stats-shipper-vX.Y.Z`.

## [Unreleased]

### Changed

- README (EN + DE) and a code comment: `VG_Match:` (winner) came with mod
  v0.15.0, not "after v0.15.0".

## [0.2.0] - 2026-12-09

### Added

- Game modes (mod v0.18.0+): the per-map `VG_Mode:` summary is sent as
  `game_mode` (mode, Lua flag, rounds, round wins, map winner, the player
  behind `winnerclient=` / Trickjump's `bestclient=` with GUID hash, name
  and bot flag, and up to 16 numeric mode fields). The per-mode lines
  `VG_HnS` / `VG_Zombie` / `VG_LMS` / `VG_OITC` (score lines),
  `VG_GunGame` (round end, steals), `VG_Duel` (match end) and
  `VG_Trickjump` (runs) are summed per player into `mode_stats`, only for
  the mode the summary names. Both fields are optional on the website
  (`schema` stays 1); older websites ignore them. Tests build their lines
  from the mod's format strings.

### Changed

- README (EN + DE): the game-mode lines (`VG_Mode`, `VG_HnS`,
  `VG_Zombie`, `VG_LMS`, `VG_OITC`, `VG_GunGame`, `VG_Duel`,
  `VG_Trickjump`) are documented with their `mode_stats` keys; the old
  note that `VG_HnS:` is not shipped is gone. The website's new `rated`
  answer field is explained.

## [0.1.0] - 2026-12-06

### Added

- First release: follows a VanguardMod server's `games.log` (partial
  lines, rename and copytruncate rotation, resume offset in
  `state.json`), assembles every finished match (`InitGame` … `Exit:` …
  `ShutdownGame`) with participants, kills/deaths, score, play time,
  shots/hits/headshots/damage, team scores, the winner (mod `VG_Match`
  line or LMS/surrender exit texts), GUID hashes from the mod's
  `VG_Player` / `VG_DogTag` lines and dog tags, and sends it to
  vanguardmod.com (`POST /api/v1/matches`, `schema: 1`) with a server
  API key (ability `matches.submit`).
- Local spool with retry, exponential backoff (5 s to 10 min, jitter),
  `Retry-After` support, `rejected/` for invalid matches, and a
  deterministic match id so re-reads never double-count.
- Config via flags or env (`STATS_URL`, `STATS_KEY`, `STATS_KEY_FILE`,
  `STATS_LOG`, `STATS_STATE_DIR`), `-parent-pid` for the Pterodactyl
  egg, `-dry-run`, `-once`, `-from-start`.
- Static binaries for Linux x86_64 and aarch64; README in English and
  German.
