# Changelog

All notable changes to **banlist** (`fetch-banlist.sh`) are documented in
this file. German entries follow each English one.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Tags follow the monorepo prefix convention: `banlist-vMAJOR.MINOR.PATCH`
(no release yet; run it from `main`).

## [Unreleased]

### Added

- `fetch-banlist.sh`: downloads the signed VanguardMod global ban list to
  `<fs_homepath>/<fs_game>/vanguardmod/banlist.txt`, where the mod reads
  it, for servers that do not use the Pterodactyl egg. It uses a
  conditional GET, https only, a 20 s timeout and a 4 MiB cap. It replaces
  the file only with a complete `VGBANLIST 1` file whose serial is not
  older, only when the bytes differ, and only by atomic rename. Every
  problem keeps the file on disk and exits 1. Options `-q`, `-v` and
  `-u URL`; `VG_BANLIST_URL` and `VG_BANLIST_FILE`. The fetch block is
  byte-identical to the egg's start script, and the tests pin its
  SHA-256.
- systemd service + timer (every 5 minutes) and a cron example.
- Tests (`tests/run_tests.sh`): stub curl plus the real curl against a
  local HTTPS server. CI: `banlist-ci.yml`.

### Hinzugefügt (Deutsch)

- `fetch-banlist.sh`: lädt die signierte globale VanguardMod-Bannliste
  nach `<fs_homepath>/<fs_game>/vanguardmod/banlist.txt`, wo die Mod sie
  liest, für Server ohne das Pterodactyl-Egg. Es nutzt ein bedingtes GET,
  nur https, ein Zeitlimit von 20 s und höchstens 4 MiB. Es ersetzt die
  Datei nur durch eine vollständige `VGBANLIST 1`-Datei mit nicht älterer
  Seriennummer, nur wenn sich der Inhalt unterscheidet, und nur per
  atomarem Umbenennen. Jedes Problem behält die vorhandene Datei und endet
  mit 1. Optionen `-q`, `-v` und `-u URL`; `VG_BANLIST_URL` und
  `VG_BANLIST_FILE`. Der Download-Block ist byte-gleich mit dem
  Startskript des Eggs, und die Tests prüfen seine SHA-256.
- systemd-Service und -Timer (alle 5 Minuten) und ein cron-Beispiel.
- Tests (`tests/run_tests.sh`): Stub-curl und das echte curl gegen einen
  lokalen HTTPS-Server. CI: `banlist-ci.yml`.
