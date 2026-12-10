// Package match turns VanguardMod games.log lines into finished matches
// in the JSON shape of the website's POST /api/v1/matches (contract
// `schema: 1`, see the website's MatchesController and README.md).
package match

// Payload is one finished match, exactly the request body of
// POST /api/v1/matches. Field names and limits are part of the website
// contract; change them only together with the website.
type Payload struct {
	Schema          int           `json:"schema"`
	MatchID         string        `json:"match_id"`
	Map             string        `json:"map"`
	Gametype        string        `json:"gametype"`
	Mode            string        `json:"mode"`
	StartedAt       string        `json:"started_at"`
	EndedAt         string        `json:"ended_at"`
	DurationSeconds int           `json:"duration_seconds"`
	Winner          *string       `json:"winner"`
	ScoreAxis       *int          `json:"score_axis,omitempty"`
	ScoreAllies     *int          `json:"score_allies,omitempty"`
	ExitReason      string        `json:"exit_reason,omitempty"`
	ModVersion      string        `json:"mod_version,omitempty"`
	Participants    []Participant `json:"participants"`
	// GameMode is the mod's per-map `VG_Mode:` summary (mod v0.18.0+),
	// nil on a map without a vg_mode game mode. Optional on the website
	// (added 2026-12-09 without a schema bump: an older website ignores
	// the unknown key, an older shipper simply never sends it).
	GameMode *GameMode `json:"game_mode,omitempty"`
}

// GameMode is the result of a VanguardMod game mode (Hide 'n Seek, Gun
// Game, Zombie, LMS, One in the Chamber, Duel, Trickjump or a Lua mode) on
// one map, from the line the mod writes once at the intermission:
//
//	VG_Mode: mode=<name> rounds=<n> axiswins=<n> allieswins=<n> winner=<axis|allies|draw|player|none>[ <mode fields>]
type GameMode struct {
	Name       string `json:"name"`
	Lua        bool   `json:"lua"`
	Rounds     int    `json:"rounds"`
	AxisWins   int    `json:"axis_wins"`
	AlliesWins int    `json:"allies_wins"`
	Winner     string `json:"winner"`
	// WinnerPlayer is the player behind `winnerclient=` (Gun Game, LMS
	// free-for-all, One in the Chamber, Duel), BestPlayer the one behind
	// Trickjump's `bestclient=`. Resolved from the slot at the moment of
	// the line, so a later reconnect into that slot cannot change it.
	WinnerPlayer *ModePlayer `json:"winner_player,omitempty"`
	BestPlayer   *ModePlayer `json:"best_player,omitempty"`
	// Stats are the remaining numeric mode fields (steals, kills, runs,
	// best …), at most maxModeStats, keys [a-z][a-z0-9_]*.
	Stats map[string]int `json:"stats,omitempty"`
}

// ModePlayer identifies a player of a mode result the same way a
// Participant does: GUID hash (nil if unknown), name with colour codes,
// bot flag. The website links it to a player only through the hash.
type ModePlayer struct {
	Guid *string `json:"guid"`
	Name string  `json:"name"`
	Bot  bool    `json:"bot"`
}

// Participant is one player session of the match. Guid is the
// guid_sha256 from the mod's VG_Player / VG_DogTag lines, nil when the
// log has none (old mod, no valid cl_guid) — the website then skips the
// row, it never invents an identity.
type Participant struct {
	Client            int      `json:"client"`
	Guid              *string  `json:"guid"`
	Name              string   `json:"name"`
	Team              string   `json:"team"`
	Bot               bool     `json:"bot"`
	Kills             int      `json:"kills"`
	Deaths            int      `json:"deaths"`
	Score             int      `json:"score"`
	TimePlayedSeconds int      `json:"time_played_seconds"`
	Headshots         int      `json:"headshots"`
	DamageGiven       int      `json:"damage_given"`
	DamageReceived    int      `json:"damage_received"`
	ShotsFired        int      `json:"shots_fired"`
	ShotsHit          int      `json:"shots_hit"`
	DogTags           *DogTags `json:"dogtags,omitempty"`
	// ModeStats are this player's numbers in the map's game mode, summed
	// over its rounds from the per-mode lines (VG_HnS/VG_Zombie/VG_LMS/
	// VG_OITC score lines, VG_GunGame round ends and steals, VG_Duel match
	// ends, VG_Trickjump runs). Keys per mode: see modeStatLine. Only sent
	// together with GameMode, and only the stats of THAT mode.
	ModeStats map[string]int `json:"mode_stats,omitempty"`
}

// DogTags is the per-player dog-tag tally of the mod's stats block
// (vg_fun_dogtags, mod v0.15.0). Absent for servers without the feature.
type DogTags struct {
	Collected int `json:"collected"`
	Denied    int `json:"denied"`
}
