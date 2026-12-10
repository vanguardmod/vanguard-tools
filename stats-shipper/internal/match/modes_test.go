package match

import (
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"testing"
)

// The format strings below are copied verbatim from the mod (vanguard
// v0.23.0; unchanged since they were copied from main after v0.22.0),
// file and function in the comment. The tests build
// their lines with fmt.Sprintf from them, so a change of the mod's format
// that breaks the parser shows up as a diff against these copies.
const (
	// g_vg_mode.c vg_Mode_LogStats
	fmtModeSummary = "VG_Mode: mode=%s rounds=%d axiswins=%d allieswins=%d winner=%s%s%s"
	// g_vg_fun_hns.c (round end, one per player)
	fmtHnSScore = "VG_HnS: round=%d score client=%d role=%s found=%d infected=%d finds=%d alive=%d xp=%d"
	// g_vg_mode_zombie.c (round end, one per player)
	fmtZMScore = "VG_Zombie: round=%d score client=%d role=%s first=%d infections=%d alive=%d xp=%d"
	// g_vg_mode_lms.c (round end, one per player)
	fmtLMSScore = "VG_LMS: round=%d score client=%d kills=%d alive=%d survived=%d xp=%d"
	// g_vg_mode_oitc.c (round end, one per player)
	fmtOITCScore = "VG_OITC: round=%d score client=%d kills=%d lives=%d alive=%d survived=%d refunds=%d xp=%d"
	// g_vg_mode_gungame.c vg_GG_LogStep / round end
	fmtGGStep = "VG_GunGame: round=%d step client=%d from=%d to=%d weapon=%s why=%s"
	fmtGGEnd  = "VG_GunGame: round=%d end winner=%d team=%s reason=%s duration=%d axiswins=%d allieswins=%d"
	// g_vg_mode_duel.c (match end)
	fmtDuelEnd = "VG_Duel: match end winner=%d a=%d b=%d score=%d:%d reason=%s"
	// g_vg_mode_trickjump.c (finished run)
	fmtTJRun = "VG_Trickjump: run client=%d time=%d cps=%d pb=%d record=%d rank=%d prevpb=%d prevrecord=%d stored=%d"
)

// Synthetic GUID hashes (not real players).
const (
	guidM1 = "1111111111111111111111111111111111111111111111111111111111111111"
	guidM2 = "2222222222222222222222222222222222222222222222222222222222222222"
)

// at prefixes a mod line with the default g_logTimestamp level time.
func at(ms int, format string, args ...any) string {
	return fmt.Sprintf("%8d %s", ms, fmt.Sprintf(format, args...))
}

// summary builds the VG_Mode line exactly like vg_Mode_LogStats (the
// extra fields joined with one blank).
func summary(ms int, mode string, rounds, ax, al int, winner, extra string) string {
	sep := ""
	if extra != "" {
		sep = " "
	}
	return at(ms, fmtModeSummary, mode, rounds, ax, al, winner, sep, extra)
}

// modeMap wraps mode lines into a finished fun map with two humans
// (slot 0 axis, slot 1 allies) and a bot (slot 2 allies).
func modeMap(t *testing.T, lines ...string) Payload {
	t.Helper()
	all := []string{
		`       0 InitGame: \mapname\oasis mode=fun`,
		`       0 map: oasis`,
		`       0 gametype: Objective`,
		`       0 gametime: Wed Dec 09 12:00:00 2026`,
		`    1000 ClientUserinfoChanged: 0 n\^1Red^7Fox\t\1\c\0`,
		`    1000 VG_Player: client=0 guid=` + guidM1 + ` team=axis`,
		`    1000 ClientUserinfoChanged: 1 n\Blue\t\2\c\0`,
		`    1000 VG_Player: client=1 guid=` + guidM2 + ` team=allies`,
		`    1000 ClientUserinfoChanged: 2 n\[BOT]Axel\t\2\c\0`,
		`    1000 VG_Player: client=2 guid=bot team=allies`,
	}
	all = append(all, lines...)
	all = append(all, `  900000 ShutdownGame:`)
	got := feedLines(&Assembler{Instance: "i", LogID: "l"}, all...)
	if len(got) != 1 {
		t.Fatalf("matches = %d, want 1", len(got))
	}
	return got[0].Payload
}

func byClient(t *testing.T, p Payload, n int) Participant {
	t.Helper()
	for _, q := range p.Participants {
		if q.Client == n {
			return q
		}
	}
	t.Fatalf("no participant in slot %d", n)
	return Participant{}
}

func eq(t *testing.T, what string, got, want any) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%s = %#v, want %#v", what, got, want)
	}
}

// Gun Game free-for-all: the summary names the winner by slot, the
// round end and a steal count for that player.
func TestModeGunGameWinnerAndStats(t *testing.T) {
	p := modeMap(t,
		at(100000, fmtGGStep, 1, 0, 4, 5, "fg42", "steal"),
		at(101000, fmtGGStep, 1, 1, 5, 4, "mp40", "stolen"),
		at(400000, fmtGGEnd, 1, 0, "axis", "ladder", 300, 0, 0),
		at(400000, "Exit: Gun Game: Red wins."),
		summary(400050, "gungame", 1, 0, 0, "player", "winnerclient=0 steps=16 steals=1 demotions=0"),
	)
	gm := p.GameMode
	if gm == nil {
		t.Fatal("game_mode missing")
	}
	eq(t, "mode", [4]any{gm.Name, gm.Rounds, gm.Winner, gm.Lua}, [4]any{"gungame", 1, "player", false})
	if gm.WinnerPlayer == nil || gm.WinnerPlayer.Guid == nil || *gm.WinnerPlayer.Guid != guidM1 || gm.WinnerPlayer.Name != "^1Red^7Fox" || gm.WinnerPlayer.Bot {
		t.Fatalf("winner_player = %+v", gm.WinnerPlayer)
	}
	// Slots are resolved, not shipped as numbers.
	eq(t, "stats", gm.Stats, map[string]int{"steps": 16, "steals": 1, "demotions": 0})
	eq(t, "red mode_stats", byClient(t, p, 0).ModeStats, map[string]int{"round_wins": 1, "steals": 1})
	eq(t, "blue mode_stats", byClient(t, p, 1).ModeStats, map[string]int(nil))
}

// A bot winner keeps its name and the bot flag, never a GUID.
func TestModeBotWinner(t *testing.T) {
	p := modeMap(t,
		at(400000, "Exit: Timelimit hit."),
		summary(400050, "oitc", 3, 0, 0, "player", "kills=20 refunds=18 draws=0 hurryrounds=1 winnerclient=2"),
	)
	w := p.GameMode.WinnerPlayer
	if w == nil || !w.Bot || w.Guid != nil || w.Name != "[BOT]Axel" {
		t.Fatalf("winner_player = %+v", w)
	}
}

// Every mode's per-player lines, summed over rounds, only for the mode the
// summary names.
func TestModePerPlayerStats(t *testing.T) {
	cases := []struct {
		name  string
		lines []string
		sum   string
		want0 map[string]int
		want1 map[string]int
	}{
		{"hns", []string{
			at(60000, fmtHnSScore, 1, 0, "seeker", 0, 0, 2, 360, 12),
			at(60000, fmtHnSScore, 1, 1, "hider", 1, 1, 0, 97, 3),
			at(120000, fmtHnSScore, 2, 0, "hider", 0, 0, 0, 360, 10),
			at(120000, fmtHnSScore, 2, 1, "seeker", 0, 0, 1, 360, 5),
		}, summary(400050, "hns", 2, 1, 1, "draw", "found=3 survived=1"),
			map[string]int{"rounds": 2, "finds": 2, "survived": 1},
			map[string]int{"rounds": 2, "finds": 1}},
		{"zombie", []string{
			at(60000, fmtZMScore, 1, 0, "zombie", 1, 3, 0, 18),
			at(60000, fmtZMScore, 1, 1, "human", 0, 0, 120, 9),
		}, summary(400050, "zombie", 1, 0, 1, "allies", "zteam=axis infections=3 survivors=1 zombiewins=0 humanwins=1"),
			map[string]int{"rounds": 1, "infections": 3},
			map[string]int{"rounds": 1, "infections": 0, "survived": 1}},
		{"lms", []string{
			at(60000, fmtLMSScore, 1, 0, 2, 94, 1, 19),
			at(60000, fmtLMSScore, 1, 1, 0, 50, 0, 2),
			at(120000, fmtLMSScore, 2, 0, 1, 40, 0, 5),
		}, summary(400050, "lms", 2, 0, 0, "player", "teams=0 kills=3 draws=0 hurryrounds=1 winnerclient=0"),
			map[string]int{"rounds": 2, "kills": 3, "survived": 1},
			map[string]int{"rounds": 1, "kills": 0, "survived": 0}},
		{"oitc", []string{
			at(60000, fmtOITCScore, 1, 0, 5, 2, 194, 1, 5, 20),
			at(60000, fmtOITCScore, 1, 1, 1, 0, 80, 0, 1, 4),
		}, summary(400050, "oitc", 1, 0, 0, "player", "kills=6 refunds=6 draws=0 hurryrounds=0 winnerclient=0"),
			map[string]int{"rounds": 1, "kills": 5, "survived": 1},
			map[string]int{"rounds": 1, "kills": 1, "survived": 0}},
		{"duel", []string{
			at(60000, fmtDuelEnd, 1, 1, 0, 5, 3, "kill"),
			at(120000, fmtDuelEnd, 1, 1, 0, 5, 1, "forfeit"),
		}, summary(400050, "duel", 14, 0, 0, "player", "matches=2 duelrounds=14 winnerclient=1"),
			map[string]int{"matches": 2},
			map[string]int{"matches": 2, "match_wins": 2}},
		{"trickjump", []string{
			at(60000, fmtTJRun, 0, 85002, 1, 1, 0, 2, 0, 84100, 1),
			at(90000, fmtTJRun, 0, 83412, 1, 1, 1, 1, 85002, 84100, 1),
			at(95000, fmtTJRun, 1, 99000, 1, 1, 0, 3, 0, 83412, 1),
		}, summary(400050, "trickjump", 0, 0, 0, "none", "course=1a2b3c4d runs=3 finishes=3 pbs=3 records=1 best=83412 bestclient=0"),
			map[string]int{"runs": 2, "records": 1, "best": 83412},
			map[string]int{"runs": 1, "records": 0, "best": 99000}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			lines := append(append([]string{}, c.lines...), at(400000, "Exit: Timelimit hit."), c.sum)
			p := modeMap(t, lines...)
			eq(t, "mode", p.GameMode.Name, c.name)
			eq(t, "slot 0", byClient(t, p, 0).ModeStats, c.want0)
			eq(t, "slot 1", byClient(t, p, 1).ModeStats, c.want1)
		})
	}
}

// Trickjump: the best run's player, the course hash is not a stat.
func TestModeTrickjumpBest(t *testing.T) {
	p := modeMap(t,
		at(400000, "Exit: Timelimit hit."),
		summary(400050, "trickjump", 0, 0, 0, "none", "course=12345678 runs=3 finishes=1 pbs=1 records=1 best=83412 bestclient=1"),
	)
	gm := p.GameMode
	if gm.BestPlayer == nil || *gm.BestPlayer.Guid != guidM2 || gm.WinnerPlayer != nil {
		t.Fatalf("best/winner = %+v / %+v", gm.BestPlayer, gm.WinnerPlayer)
	}
	if _, ok := gm.Stats["course"]; ok {
		t.Fatal("course hash shipped as a stat")
	}
	eq(t, "best", gm.Stats["best"], 83412)
}

// A Lua mode: lua=1 and the file are flags, not stats; text fields and
// odd keys are dropped; the stats are capped.
func TestModeLuaAndFieldFilter(t *testing.T) {
	extra := "lua=1 file=example_oitc.lua kills=31 Bad=1 note=hello neg=-5 big=3000000000 noeq"
	for i := 0; i < 20; i++ {
		extra += fmt.Sprintf(" f%02d=%d", i, i)
	}
	p := modeMap(t,
		at(400000, "Exit: Timelimit hit."),
		summary(400050, "oitc-teams", 5, 2, 3, "allies", extra),
	)
	gm := p.GameMode
	eq(t, "name/lua/winner", [3]any{gm.Name, gm.Lua, gm.Winner}, [3]any{"oitc-teams", true, "allies"})
	eq(t, "kills", gm.Stats["kills"], 31)
	for _, k := range []string{"lua", "file", "Bad", "note", "neg", "big"} {
		if _, ok := gm.Stats[k]; ok {
			t.Fatalf("stat %q should be dropped", k)
		}
	}
	eq(t, "cap", len(gm.Stats), maxModeStats)
}

// The mode switched during the map (callvote mode): only the stats of the
// mode the summary names are shipped; a second summary line is ignored.
func TestModeSwitchAndSecondSummary(t *testing.T) {
	p := modeMap(t,
		at(60000, fmtHnSScore, 1, 0, "seeker", 0, 0, 4, 360, 12),
		at(200000, fmtZMScore, 1, 0, "zombie", 1, 2, 0, 18),
		at(400000, "Exit: Timelimit hit."),
		summary(400050, "zombie", 1, 1, 0, "axis", "zteam=axis infections=2"),
		summary(400100, "hns", 9, 9, 9, "allies", ""),
	)
	eq(t, "mode", p.GameMode.Name, "zombie")
	eq(t, "winner", p.GameMode.Winner, "axis")
	eq(t, "stats", byClient(t, p, 0).ModeStats, map[string]int{"rounds": 1, "infections": 2})
}

// A normal map: no game_mode key at all, no mode_stats, and the other
// VG_Mode lines (select, mapclock, lua errors) are not taken for a summary.
func TestNoModeKeepsPayloadUnchanged(t *testing.T) {
	p := modeMap(t,
		at(500, "VG_Mode: select mode=none prev=none source=cvar"),
		at(600, "VG_Mode: mapclock mode=none maptime=0 limit=map"),
		at(700, `VG_Mode: lua error mode=- file=x.lua callback=timer error="boom"`),
		at(60000, fmtHnSScore, 1, 0, "seeker", 0, 0, 4, 360, 12),
		at(400000, "Exit: Timelimit hit."),
	)
	if p.GameMode != nil {
		t.Fatalf("game_mode = %+v", p.GameMode)
	}
	b, _ := json.Marshal(p)
	if strings.Contains(string(b), "game_mode") || strings.Contains(string(b), "mode_stats") {
		t.Fatalf("JSON carries mode keys: %s", b)
	}
}

// The JSON field names are the website contract (MatchesController).
func TestModeJSONShape(t *testing.T) {
	p := modeMap(t,
		at(400000, fmtGGEnd, 1, 1, "allies", "ladder", 300, 0, 0),
		at(400000, "Exit: Timelimit hit."),
		summary(400050, "gungame", 1, 0, 0, "player", "winnerclient=1 steps=16 steals=0 demotions=0"),
	)
	b, err := json.Marshal(p)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		`"game_mode":{"name":"gungame","lua":false,"rounds":1,"axis_wins":0,"allies_wins":0,"winner":"player","winner_player":{"guid":"` + guidM2 + `","name":"Blue","bot":false},"stats":{`,
		`"mode_stats":{"round_wins":1}`,
	} {
		if !strings.Contains(string(b), want) {
			t.Fatalf("JSON lacks %s\n%s", want, b)
		}
	}
}
