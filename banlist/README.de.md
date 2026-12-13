# banlist: die globale VanguardMod-Bannliste aktuell halten

*English: [README.md](README.md)*

Mit `vg_banlist 1` (Standard) weist ein VanguardMod-Server Spieler ab, die
auf der **globalen VanguardMod-Bannliste** stehen. Die Mod lädt diese Liste
nicht selbst herunter. Sie prüft eine signierte Datei auf der Platte:

```
<fs_homepath>/<fs_game>/vanguardmod/banlist.txt
```

Die Mod prüft bei jedem Mapstart die Ed25519-Signatur, das Ablaufdatum und
eine Seriennummer, die nie zurückgehen darf. Neuere Builds lesen die Datei
außerdem innerhalb von etwa einer Minute nach einer Änderung neu ein und
werfen gerade gelistete Spieler vom Server. **Irgendetwas muss die Datei
dort ablegen und aktuell halten.** Auf Servern mit dem
[Pterodactyl-Egg](https://github.com/vanguardmod/vanguard-egg) erledigt das
das Egg selbst (ab Egg v1.3.4). Auf allen anderen Servern nimmst du
`fetch-banlist.sh` aus diesem Ordner.

## Was `fetch-banlist.sh` macht

- Es lädt die Liste von `https://vanguardmod.com/api/v1/banlist`
  (änderbar mit `-u URL` oder `VG_BANLIST_URL`, nur https).
- Es schickt ein bedingtes GET mit `ETag` / `Last-Modified` der letzten
  Antwort, gespeichert neben der Datei als `banlist.etag` und
  `banlist.last-modified`. Eine unveränderte Liste kostet eine kleine
  `304 Not Modified`-Antwort.
- Es ersetzt die Datei nur, wenn all das zutrifft:
  - die Antwort ist eine vollständige `VGBANLIST 1`-Datei (erste Zeile,
    Seriennummer, `sig`-Zeile am Ende, kein CR, höchstens 4 MiB);
  - ihre Seriennummer ist nicht älter als die vorhandene;
  - der Inhalt unterscheidet sich, sodass Größe und Änderungszeit sich nur
    bei einer echten Änderung ändern;
  - der Tausch ist ein atomares Umbenennen im selben Verzeichnis.
- Bei jedem Problem (Website nicht erreichbar, Zeitüberschreitung, eine
  Fehlerseite, eine kaputte oder ältere Liste) bleibt die vorhandene Datei
  unangetastet, und das Skript endet mit 1.
- Die Signatur prüft es nie. Das macht die Mod.

Der Download-Code ist derselbe Block wie im Startskript des Eggs und wird
byte-gleich gehalten: die Tests beider Repositories prüfen seine SHA-256.

## Aufruf

```
fetch-banlist.sh [-q | -v] [-u URL] ZIEL
```

| Argument | Bedeutung |
|---|---|
| `ZIEL` | das Mod-Verzeichnis des Servers `<fs_homepath>/<fs_game>`, z. B. `~/.etlegacy/vanguard` (üblich); oder dessen Unterordner `vanguardmod/`; oder der volle Pfad von `banlist.txt`. Statt `ZIEL` geht auch `VG_BANLIST_FILE` (voller Pfad). |
| `-u URL` | andere Quelle (nur https); Standard `VG_BANLIST_URL`, sonst `https://vanguardmod.com/api/v1/banlist` |
| `-q` | still: keine Ausgabe, außer etwas stimmt nicht (für cron) |
| `-v` | ausführlich: zusätzlich URL und Datei ausgeben |
| `-h` | Hilfe |

Exit-Codes:

| Code | Bedeutung |
|---|---|
| `0` | aktualisiert oder unverändert |
| `1` | ein Problem; die Datei auf der Platte wurde nicht angefasst (Meldung auf stderr) |
| `64` | Aufruffehler: unbekannte Option, kein `ZIEL`, ein Mod-Verzeichnis, das es nicht gibt (Tippfehler), eine URL, die nicht schlicht `https://` ist |

Braucht bash 4+, curl, coreutils, grep, sed und cmp (auf Linux-Servern
Standard). Als **der Benutzer, der den Spielserver betreibt**, ausführen:
die Mod schreibt `banlist.serial` in dasselbe Verzeichnis `vanguardmod/`.

Wo liegt `fs_homepath`? Dort, wo die Kommandozeile oder Config des Servers
es hinsetzt (`+set fs_homepath …`). Standard bei ETLegacy ist
`~/.etlegacy` des Benutzers, der den Server startet; das Mod-Verzeichnis
ist also meist `~/.etlegacy/vanguard`. Der Konsolenbefehl `path` des
Servers zeigt die benutzten Pfade.

## Alle 5 Minuten: systemd-Timer

1. Dieses Repository (oder nur `banlist/`) auf den Server kopieren, z. B.
   nach `/opt/vanguard-tools`.
2. Die drei `EDIT`-Zeilen in
   [`systemd/vanguard-banlist.service`](systemd/vanguard-banlist.service)
   anpassen: Benutzer und Gruppe des Spielservers und sein Mod-Verzeichnis.
3. Als root:

   ```bash
   cp systemd/vanguard-banlist.service systemd/vanguard-banlist.timer /etc/systemd/system/
   systemctl daemon-reload
   systemctl enable --now vanguard-banlist.timer
   systemctl start vanguard-banlist.service     # erster Download sofort
   journalctl -u vanguard-banlist.service       # nur Probleme werden geloggt (-q)
   ```

Der Timer lädt 1 Minute nach dem Booten und danach alle 5 Minuten, mit bis
zu 30 s Zufallsverzögerung, damit nicht alle Server in derselben Sekunde
fragen. Bei mehreren Spielservern auf einer Maschine beide Units pro Server
einmal kopieren (`vanguard-banlist-<name>.service` / `.timer`; `Unit=` im
Timer zeigt auf seinen Service).

## Alle 5 Minuten: cron

Als Benutzer des Spielservers (`crontab -e`), siehe
[`cron.example`](cron.example):

```
2-59/5 * * * * /opt/vanguard-tools/banlist/fetch-banlist.sh -q /home/etserver/.etlegacy/vanguard
```

## Prüfen, ob es läuft

- `fetch-banlist.sh -v ~/.etlegacy/vanguard` meldet z. B.
  `banlist: updated to serial 1234`, danach `banlist: unchanged` oder
  `banlist: not modified`.
- In der Serverkonsole oder per rcon zeigt `vg_banlist_status` die
  Seriennummer und die Zahl der Einträge, die der Server durchsetzt. Der
  Serverinfo-Schlüssel `vg_bl` zeigt die Seriennummer ebenfalls, oder
  `none` / `off`.
- Mod-Builds ohne das Neueinlesen nach einer Minute übernehmen eine neue
  Datei beim nächsten Mapstart, oder sofort mit rcon `vg_banlist_refresh`.

## Tests

```bash
banlist/tests/run_tests.sh
```

Die Tests nutzen ein Stub-curl für jede Antwort, die die Website geben
kann, und das echte curl gegen einen lokalen HTTPS-Server mit
Wegwerf-Zertifikat. Sie decken Aufruffehler, die `ZIEL`-Formen, die
Prüfsumme des gemeinsamen Blocks und die systemd-Units ab
(`systemd-analyze verify`, wenn vorhanden). CI:
[`banlist-ci.yml`](../.github/workflows/banlist-ci.yml).
