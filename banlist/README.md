# banlist: keep the VanguardMod global ban list current

*Deutsch: [README.de.md](README.de.md)*

With `vg_banlist 1` (the default) a VanguardMod server refuses players who
are on the **VanguardMod global ban list**. The mod does not download that
list itself. It verifies a signed file on disk:

```
<fs_homepath>/<fs_game>/vanguardmod/banlist.txt
```

The mod checks the Ed25519 signature, the expiry date and a serial number
that may never go backwards at every map start. Newer builds also re-read
the file within about a minute after it changes and drop players who were
just listed. **Something has to put the file there and keep it current.**
On servers run by the [Pterodactyl egg](https://github.com/vanguardmod/vanguard-egg)
the egg does that itself (egg v1.3.4 and later). On every other server,
use `fetch-banlist.sh` from this folder.

## What `fetch-banlist.sh` does

- It downloads the list from `https://vanguardmod.com/api/v1/banlist`
  (override with `-u URL` or `VG_BANLIST_URL`, https only).
- It sends a conditional GET with the `ETag` / `Last-Modified` of the last
  answer, stored next to the file as `banlist.etag` and
  `banlist.last-modified`. An unchanged list costs one small
  `304 Not Modified` answer.
- It replaces the file only if all of these hold:
  - the answer is a complete `VGBANLIST 1` file (first line, serial, final
    `sig` line, no CR, at most 4 MiB);
  - its serial is not older than the one on disk;
  - its bytes differ, so size and modification time change only on a real
    change;
  - the swap is an atomic rename in the same directory.
- On any problem (website down, timeout, an error page, a broken or older
  list) it keeps the file on disk untouched and exits with 1.
- It never checks the signature. The mod does that.

The fetch code is the same block as in the egg's start script, kept
byte-identical: the tests of both repositories pin its SHA-256.

## Usage

```
fetch-banlist.sh [-q | -v] [-u URL] TARGET
```

| Argument | Meaning |
|---|---|
| `TARGET` | the server's mod directory `<fs_homepath>/<fs_game>`, e.g. `~/.etlegacy/vanguard` (usual); or its `vanguardmod/` subdirectory; or the full path of `banlist.txt`. Instead of `TARGET` you can set `VG_BANLIST_FILE` (full path). |
| `-u URL` | another source (https only); default `VG_BANLIST_URL`, else `https://vanguardmod.com/api/v1/banlist` |
| `-q` | quiet: no output unless something is wrong (for cron) |
| `-v` | verbose: also print the URL and the file |
| `-h` | help |

Exit codes:

| Code | Meaning |
|---|---|
| `0` | updated, or unchanged |
| `1` | a problem; the file on disk was not touched (the message is on stderr) |
| `64` | usage error: unknown option, no `TARGET`, a mod directory that does not exist (typo), a URL that is not plain `https://` |

Needs bash 4+, curl, coreutils, grep, sed and cmp (all standard on Linux
servers). Run it as **the user that runs the game server**: the mod writes
`banlist.serial` into the same `vanguardmod/` directory.

Where is `fs_homepath`? Whatever the server's command line or config sets
(`+set fs_homepath …`). ETLegacy's default is `~/.etlegacy` of the user
that runs the server, so the mod directory is usually
`~/.etlegacy/vanguard`. The server console's `path` command shows the
paths it uses.

## Every 5 minutes: systemd timer

1. Copy this repository (or just `banlist/`) to the server, e.g.
   `/opt/vanguard-tools`.
2. Edit the three `EDIT` lines in
   [`systemd/vanguard-banlist.service`](systemd/vanguard-banlist.service):
   the user and group of the game server, and its mod directory.
3. As root:

   ```bash
   cp systemd/vanguard-banlist.service systemd/vanguard-banlist.timer /etc/systemd/system/
   systemctl daemon-reload
   systemctl enable --now vanguard-banlist.timer
   systemctl start vanguard-banlist.service     # first fetch right now
   journalctl -u vanguard-banlist.service       # only problems are logged (-q)
   ```

The timer runs the fetch 1 minute after boot and then every 5 minutes,
with up to 30 s of random delay so servers do not all ask at the same
second. For several game servers on one machine, copy both units once per
server (`vanguard-banlist-<name>.service` / `.timer`, with the timer's
`Unit=` pointing at its service).

## Every 5 minutes: cron

As the game server's user (`crontab -e`), see [`cron.example`](cron.example):

```
2-59/5 * * * * /opt/vanguard-tools/banlist/fetch-banlist.sh -q /home/etserver/.etlegacy/vanguard
```

## Check that it works

- `fetch-banlist.sh -v ~/.etlegacy/vanguard` prints e.g.
  `banlist: updated to serial 1234`, then `banlist: unchanged` or
  `banlist: not modified`.
- In the server console or over rcon, `vg_banlist_status` shows the serial
  and number of entries the server enforces. The `vg_bl` serverinfo key
  shows the serial too, or `none` / `off`.
- Mod builds without the 1-minute re-read pick up a new file at the next
  map start, or right away with rcon `vg_banlist_refresh`.

## Tests

```bash
banlist/tests/run_tests.sh
```

The tests use a stub curl for every answer the website can give, and the
real curl against a local HTTPS server with a throw-away certificate. They
cover usage errors, the `TARGET` forms, the shared-block checksum and the
systemd units (`systemd-analyze verify` when available). CI:
[`banlist-ci.yml`](../.github/workflows/banlist-ci.yml).
