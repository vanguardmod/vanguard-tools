package match

import (
	"fmt"
	"strconv"
	"strings"
)

// Game modes (2026-12-09): the mod's vg_mode framework (v0.18.0+) writes
// one summary line per map at the intermission and per-mode lines while
// the rounds run. This file turns them into Payload.GameMode and
// Participant.ModeStats. Formats: the mod's src/game/g_vg_mode*.c,
// g_vg_fun_hns.c and docs/GAME_MODES.md; the tests feed lines built from
// those format strings.

// modeSummary parses
//
//	VG_Mode: mode=<name> rounds=<n> axiswins=<n> allieswins=<n> winner=<word>[ <k=v> …]
//
// The mod writes it once per map; a second one (should never happen) is
// ignored so the first, complete result is kept. winnerclient= /
// bestclient= are resolved to the player in that slot right now — at the
// intermission the player is still connected.
func (g *game) modeSummary(text string) {
	if g.gameMode != nil {
		return
	}
	m := reMode.FindStringSubmatch(text)
	if m == nil {
		return
	}
	gm := &GameMode{
		Name:       m[1],
		Rounds:     min(atoi(m[2]), 65535),
		AxisWins:   min(atoi(m[3]), 65535),
		AlliesWins: min(atoi(m[4]), 65535),
		Winner:     m[5],
	}
	for _, f := range strings.Fields(m[6]) {
		k, v, ok := strings.Cut(f, "=")
		if !ok {
			continue
		}
		switch k {
		case "lua":
			gm.Lua = v == "1"
		case "winnerclient":
			gm.WinnerPlayer = g.modePlayer(v)
		case "bestclient":
			gm.BestPlayer = g.modePlayer(v)
		}
		if modeStatsSkip[k] || !reModeKey.MatchString(k) {
			continue
		}
		// Website range: -1 … 2e9 (-1 is the mod's "nobody"/"no time").
		n, err := strconv.Atoi(v)
		if err != nil || n < -1 || n > 2000000000 {
			continue // text field (zteam=axis, a Lua string) or out of range
		}
		if gm.Stats == nil {
			gm.Stats = map[string]int{}
		}
		if _, dup := gm.Stats[k]; !dup && len(gm.Stats) < maxModeStats {
			gm.Stats[k] = n
		}
	}
	g.gameMode = gm
}

// modePlayer resolves a slot number from the summary line. -1 (nobody) or
// a slot nobody used on this map gives nil.
func (g *game) modePlayer(v string) *ModePlayer {
	n, err := strconv.Atoi(v)
	if err != nil || n < 0 || n > 63 {
		return nil
	}
	s := g.lookup(n)
	if s == nil {
		return nil
	}
	mp := &ModePlayer{Name: truncate(s.name, 64), Bot: s.guid == "bot"}
	if mp.Name == "" {
		mp.Name = fmt.Sprintf("client %d", n)
	}
	if len(s.guid) == 64 {
		gu := s.guid
		mp.Guid = &gu
	}
	return mp
}

// lookup finds the session of a slot without creating one: the connected
// player, else the last one who left that slot during the map.
func (g *game) lookup(n int) *session {
	if s, ok := g.active[n]; ok {
		return s
	}
	for i := len(g.done) - 1; i >= 0; i-- {
		if g.done[i].client == n {
			return g.done[i]
		}
	}
	return nil
}

// modeStatLine sums the per-player mode lines into session.mode. Keys:
//
//	hns        rounds, finds (hiders found as seeker), survived (rounds as a hider never found)
//	zombie     rounds, infections, survived (rounds ended as a human)
//	lms, oitc  rounds, kills, survived
//	gungame    round_wins, steals
//	duel       matches, match_wins
//	trickjump  runs (finished runs), records (server records set), best (fastest run, ms)
//
// Lines the mode writes for other purposes (round start, joins, spawns,
// zone edits …) do not match and are skipped.
func (g *game) modeStatLine(text string) {
	switch {
	case strings.HasPrefix(text, "VG_HnS: "):
		if m := reHnSScore.FindStringSubmatch(text); m != nil {
			s := g.slot(atoi(m[1]))
			s.addMode("hns", "rounds", 1)
			s.addMode("hns", "finds", atoi(m[4]))
			if m[2] == "hider" && m[3] == "0" {
				s.addMode("hns", "survived", 1)
			}
		}
	case strings.HasPrefix(text, "VG_Zombie: "):
		if m := reZMScore.FindStringSubmatch(text); m != nil {
			s := g.slot(atoi(m[1]))
			s.addMode("zombie", "rounds", 1)
			s.addMode("zombie", "infections", atoi(m[3]))
			if m[2] == "human" {
				s.addMode("zombie", "survived", 1)
			}
		}
	case strings.HasPrefix(text, "VG_LMS: "), strings.HasPrefix(text, "VG_OITC: "):
		if m := reLMSScore.FindStringSubmatch(text); m != nil {
			mode := strings.ToLower(m[1])
			s := g.slot(atoi(m[2]))
			s.addMode(mode, "rounds", 1)
			s.addMode(mode, "kills", atoi(m[3]))
			s.addMode(mode, "survived", atoi(m[4]))
		}
	case strings.HasPrefix(text, "VG_GunGame: "):
		if m := reGGEnd.FindStringSubmatch(text); m != nil {
			if w := atoi(m[1]); w >= 0 && w <= 63 {
				g.slot(w).addMode("gungame", "round_wins", 1)
			}
		} else if m := reGGSteal.FindStringSubmatch(text); m != nil {
			g.slot(atoi(m[1])).addMode("gungame", "steals", 1)
		}
	case strings.HasPrefix(text, "VG_Duel: "):
		if m := reDuelEnd.FindStringSubmatch(text); m != nil {
			for _, x := range []string{m[2], m[3]} {
				if n := atoi(x); n >= 0 && n <= 63 {
					g.slot(n).addMode("duel", "matches", 1)
				}
			}
			if w := atoi(m[1]); w >= 0 && w <= 63 {
				g.slot(w).addMode("duel", "match_wins", 1)
			}
		}
	case strings.HasPrefix(text, "VG_Trickjump: "):
		if m := reTJRun.FindStringSubmatch(text); m != nil {
			s := g.slot(atoi(m[1]))
			s.addMode("trickjump", "runs", 1)
			s.addMode("trickjump", "records", atoi(m[3]))
			if ms := atoi(m[2]); ms > 0 {
				if old, ok := s.mode["trickjump"]["best"]; !ok || ms < old {
					s.mode["trickjump"]["best"] = ms
				}
			}
		}
	}
}

// addMode adds delta to a mode stat of the session (creating the maps).
// Sums are capped far below the website's limit.
func (s *session) addMode(mode, key string, delta int) {
	if s.mode == nil {
		s.mode = map[string]map[string]int{}
	}
	if s.mode[mode] == nil {
		s.mode[mode] = map[string]int{}
	}
	s.mode[mode][key] = min(s.mode[mode][key]+delta, 1000000)
}

// modeStatsOf returns a copy of the session's stats for the summary's
// mode, nil when there is no summary or nothing was counted.
func (g *game) modeStatsOf(s *session) map[string]int {
	if g.gameMode == nil || len(s.mode[g.gameMode.Name]) == 0 {
		return nil
	}
	out := make(map[string]int, len(s.mode[g.gameMode.Name]))
	for k, v := range s.mode[g.gameMode.Name] {
		out[k] = v
	}
	return out
}
