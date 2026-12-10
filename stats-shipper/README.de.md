# stats-shipper

[English](README.md)

`vanguard-stats-shipper` schickt beendete Matches eines VanguardMod-Servers
an vanguardmod.com. Dort erscheinen sie in der Fun-Rangliste, in den
Spielerprofilen und auf den Karten der offiziellen Server auf der Startseite.

Das Programm läuft als kleiner Begleitprozess neben `etlded` und **liest**
nur `games.log`. Die Mod selbst spricht nie mit dem Netz. Es ist eine einzige
statische Datei ohne Laufzeit-Abhängigkeiten (Go, nur Standardbibliothek),
für Linux x86_64 und aarch64.

- [So funktioniert es](#so-funktioniert-es)
- [Stats-Schlüssel holen](#stats-schlüssel-holen)
- [Starten](#starten)
- [Einstellungen](#einstellungen)
- [Was gesendet wird](#was-gesendet-wird)
- [Dateien](#dateien)
- [Fehlersuche](#fehlersuche)
- [Bauen und testen](#bauen-und-testen)

## So funktioniert es

1. Es verfolgt `games.log` wie `tail -F`. Halbe Zeilen, Log-Rotation
   (umbenennen oder copytruncate) und eine fehlende Datei sind kein Problem.
2. Ein Match reicht von `InitGame` bis `ShutdownGame`. Gezählt wird nur ein
   Match, das `Exit:` erreicht hat. Warmup, `map_restart` und eine
   Map-Abstimmung mitten in der Map senden nichts.
3. Ein beendetes Match wird zuerst in ein lokales **Spool**-Verzeichnis
   geschrieben. Erst danach rückt die Leseposition in `state.json` weiter.
4. Der Spool wird an `POST /api/v1/matches` gesendet. Eine Datei wird erst
   gelöscht, wenn die Website mit 2xx antwortet. Bei Netzwerkfehlern, 5xx
   oder 429 wird mit wachsender Pause wiederholt (5 s bis 10 min, mit
   Zufallsanteil). Ein Ausfall der Website oder ein Neustart des Shippers
   kostet also kein Match.
5. Jedes Match hat eine feste ID. Liest der Shipper ein Match nach einem
   Absturz erneut, erkennt die Website die ID und speichert es nur einmal.

Gelesene Zeilen (ETLegacy + VanguardMod): `InitGame … mode=cup|fun`,
`map:`, `gametype:`, `gametime:`, `ClientUserinfoChanged` (Name, Team),
`Kill:`, `WeaponStats:`, `ClientDisconnect:`, `Exit:`, `score:`,
`axis:/allies:` sowie die Mod-eigenen Zeilen `VG_Player:` (GUID-Hash, Mod
v0.15.0), `VG_Match:` (Gewinner, v0.15.0) und `VG_DogTag: stats`
(Hundemarken, v0.15.0).

Spielmodi (Mod v0.18.0+, `vg_mode`): die Zusammenfassung pro Map
`VG_Mode: mode=… rounds=… axiswins=… allieswins=… winner=…` wird zu
`game_mode` (Modus, Runden, Rundensiege, Map-Gewinner; `winnerclient=` /
`bestclient=` werden zum Spieler in diesem Slot aufgelöst), die Zeilen der
einzelnen Modi werden zu `mode_stats` jedes Spielers, summiert über die
Runden der Map:

| Modus | Zeilen | Schlüssel in `mode_stats` |
|---|---|---|
| `hns` | `VG_HnS: round=… score client=…` | `rounds`, `finds`, `survived` (Runden als Verstecker, nie gefunden) |
| `zombie` | `VG_Zombie: round=… score client=…` | `rounds`, `infections`, `survived` (Runden als Mensch beendet) |
| `lms` / `oitc` | `VG_LMS:` / `VG_OITC: round=… score client=…` | `rounds`, `kills`, `survived` |
| `gungame` | `VG_GunGame: round=… end winner=…`, `… step … why=steal` | `round_wins`, `steals` |
| `duel` | `VG_Duel: match end winner=… a=… b=…` | `matches`, `match_wins` |
| `trickjump` | `VG_Trickjump: run client=… time=… … record=…` | `runs`, `records`, `best` (ms) |

Übertragen werden nur die Werte des Modus, den die Zusammenfassung nennt
(wechselt der Modus mitten in der Map, wird nichts vermischt). Lua-Modi
senden `game_mode` (mit `lua: true`), aber keine `mode_stats`. Alle anderen
`VG_<Modus>:`-Zeilen (Rundenstart, Beitritte, Einstellungen, Zonen …)
werden übersprungen. Formate: `docs/GAME_MODES.md` der Mod.

## Stats-Schlüssel holen

1. Den Server auf vanguardmod.com eintragen (Server-Admin-Bereich). Der
   Server muss **verifiziert** sein: Statistiken nicht verifizierter Server
   werden abgelehnt, weil sie in öffentlichen Ranglisten landen würden.
2. Im Server-Admin-Bereich den Server öffnen, dann **API-Schlüssel** →
   **Schlüssel erstellen**. Die Fähigkeit **`matches.submit`**
   („Match-Statistiken senden“) anhaken und den Schlüssel (`vgm_…`)
   kopieren. Er wird nur einmal angezeigt.
3. Den Schlüssel dem Shipper geben (siehe unten) und wie ein Passwort
   behandeln.

## Starten

### Pterodactyl

Seit egg-v1.2.0 steckt das Programm im Image `ghcr.io/vanguardmod/gameserver`.
Im Panel die Variable **Stats key** (`STATS_KEY`) setzen und den Server neu
starten. Das Startskript startet den Shipper dann im Hintergrund, und die
Konsole meldet `stats: sending finished matches to …`. Mit leerem
`STATS_KEY` ist er aus. Details:
[pterodactyl README](https://github.com/vanguardmod/vanguard-egg/blob/main/README.de.md#match-statistiken).

### systemd

Betreibe den Shipper als systemd-Dienst neben deiner Spielserver-Unit,
damit er mit dem Server startet und stoppt, z. B.
`vanguard-stats@<instanz>.service` neben deiner `vanguard@<instanz>.service`,
mit dem Schlüssel in einer root-eigenen Datei (Rechte 0600), die die Unit
über `EnvironmentFile` liest.

### Von Hand

```sh
export STATS_KEY=vgm_dein_schluessel
./vanguard-stats-shipper -log /pfad/zum/server/vanguard/games.log
```

Der Server muss `games.log` schreiben: `set g_log "games.log"` (die
offiziellen Profile und das Egg tun das). Mit dem Standard
`g_logTimestamp 1` kommen die Spielzeiten aus dem Log selbst.

## Einstellungen

| Flag | Env | Standard | Bedeutung |
|---|---|---|---|
| `-log` | `STATS_LOG` | (Pflicht) | Pfad zu `games.log` |
| `-url` | `STATS_URL` | `https://vanguardmod.com` | Basis-URL der Website oder voller Endpunkt; `http://` nur für localhost |
| `-key-file` | `STATS_KEY_FILE` | | Datei mit dem Schlüssel, sonst `STATS_KEY` aus der Umgebung. Den Schlüssel nie als Argument übergeben (`ps` zeigt Argumente allen Benutzern) |
| `-state-dir` | `STATS_STATE_DIR` | `<Log-Ordner>/.stats-shipper` | `state.json` und Spool |
| `-from-start` | | aus | nur beim allerersten Start: das ganze vorhandene Log lesen (Nachtragen). Standard: am Ende beginnen, alte Geschichte wird nicht gesendet |
| `-parent-pid` | | | beenden, wenn dieser Prozess weg ist (das Egg übergibt die PID von etlded) |
| `-mod-version` | `STATS_MOD_VERSION` | | wird als `mod_version` mitgeschickt |
| `-once` | | | bis zum Ende lesen, einmal senden, beenden |
| `-dry-run` | | | Matches als JSON ausgeben statt senden (kein Schlüssel nötig) |
| `-poll` | | `1s` | Prüfabstand des Logs |
| `-version` | | | Version ausgeben |

Exit-Codes: `0` normales Ende (SIGTERM/SIGINT oder Elternprozess weg),
`1` Laufzeitfehler, `2` falsche Einstellung (kein Schlüssel, Schlüssel ohne
`vgm_`, URL ohne https).

## Was gesendet wird

Ein JSON-Dokument pro beendetem Match (`schema: 1`). Das Beispiel steht im
[englischen README](README.md#what-is-sent). Wichtig:

- `guid` ist der **guid_sha256**, den die Mod in `games.log` schreibt
  (`VG_Player`, `VG_DogTag`), derselbe Wert wie bei `/vg_link` und
  der globalen Bannliste. Die rohe `cl_guid` steht nie in `games.log`, und der Shipper
  sendet nie eine IP-Adresse. Ohne Hash (alte Mod, Spieler ohne gültige
  GUID) ist `guid` `null`, und die Website speichert die Zeile nicht.
- `name` ist der Spielname mit Farbcodes; die Website zeigt ihn ohne.
- Bots werden mit `"bot": true` gesendet und von der Website nicht
  gespeichert.
- `winner` ist `null`, wenn das Log keinen Gewinner nennt (Objective-Maps
  vor der `VG_Match`-Zeile der Mod).
- `dogtags` gibt es nur auf Servern mit `vg_fun_dogtags 1`. Ältere Server
  lassen das Feld einfach weg.
- `game_mode` gibt es nur auf Maps mit Spielmodus (`vg_mode`), z. B.
  `{"name": "gungame", "lua": false, "rounds": 1, "axis_wins": 0,
  "allies_wins": 0, "winner": "player", "winner_player": {"guid": "<64 hex>",
  "name": "^1Player", "bot": false}, "stats": {"steps": 16, "steals": 4,
  "demotions": 2}}`; dann kann jeder Teilnehmer `mode_stats` tragen
  (Tabelle oben). Auch auf der Website optional, `schema` bleibt 1.
- Die Website antwortet mit `rated: true|false`: ob das Match das
  Cup-Rating der Spieler verändert hat (nur Cup-Matches, ohne Spielmodus,
  ohne Bots).

Regeln der Website: nur verifizierte Server, höchstens 64 Teilnehmer,
`match_id` eindeutig pro Server, das Match höchstens 30 Tage alt.

## Dateien

Im State-Ordner (Standard `<Log-Ordner>/.stats-shipper/`, Rechte 0700):

- `state.json`: Installations-ID, Datei-ID von `games.log`, Leseposition.
- `spool/*.json`: noch nicht gesendete Matches (höchstens 2000; darüber
  fällt das älteste weg, mit Log-Zeile).
- `spool/rejected/`: Matches, die die Website als ungültig abgelehnt hat
  (HTTP 400/413/422), mit `.reason`-Datei. Sie werden nicht wiederholt.
  Höchstens 100 bleiben liegen.

Wer den State-Ordner löscht, setzt alles zurück. Der nächste Start beginnt
dann am Ende des Logs.

## Fehlersuche

| Log-Zeile | Bedeutung |
|---|---|
| `HTTP 401 … check STATS_KEY` | Schlüssel falsch, widerrufen, abgelaufen oder ohne `matches.submit` |
| `HTTP 403 … server is verified` | Server auf der Website noch nicht verifiziert; der Spool bleibt erhalten |
| `rejected … (moved to rejected/)` | Website hat das Match abgelehnt (siehe `.reason`-Datei) |
| `match finished: … 0 with GUID hash` | der Server hat eine Mod ohne `VG_Player` (vor v0.15.0): das Match zählt, die Spieler nicht |
| nach `following …` passiert nichts | `games.log` wird nicht geschrieben (`g_log` prüfen) oder es ist noch kein Match zu Ende |

## Bauen und testen

```sh
cd stats-shipper
go test ./...
CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.version=$(sed s/^v// VERSION)" -o vanguard-stats-shipper .
```

Die Tests nutzen ein `games.log` von einem VanguardMod-Testserver mit
Omni-Bots (Fun-Modus, Hundemarken an) sowie künstliche Logs für Menschen,
Teamkills, Reconnects, alle `g_logTimestamp`-Formate, Rotation und die
Spool-/Wiederholungslogik. Releases: Tag `stats-shipper-vX.Y.Z` →
GitHub-Release mit `vanguard-stats-shipper-linux-x86_64`, `-linux-aarch64`
und `SHA256SUMS`.
