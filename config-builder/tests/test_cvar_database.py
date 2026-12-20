# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 wahke
# SPDX-FileCopyrightText: 2026 VanguardMod Project Contributors
"""Unit tests for ``core.cvar_database``.

Two test surfaces:

1. The bundled ``data/cvars.yaml`` file loads and validates against the
   schema. This is the contract that lets non-coders edit the database
   without breaking the tool: if their YAML is malformed, they see a
   clear error at startup, not a crash deep in the GUI.

2. Schema-level rejections — pinned-down examples for each kind of bad
   input (missing required fields, unknown fields, default outside
   range, etc.). These are the contract for *what counts as a valid
   cvars.yaml*.
"""
from __future__ import annotations

import textwrap
from pathlib import Path

import pytest

from vanguard_config_builder.core.cvar_database import (
    CvarDatabase,
    CvarDatabaseError,
    EnumCvar,
    IntCvar,
    default_database_path,
    load_cvar_database,
)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def _write_yaml(tmp_path: Path, content: str) -> Path:
    """Drop *content* into a temp cvars.yaml and return the path."""
    target = tmp_path / "cvars.yaml"
    target.write_text(textwrap.dedent(content), encoding="utf-8")
    return target


_MINIMAL = """\
schema_version: 1
categories:
  - { id: net, label: "Net", order: 1 }
cvars:
  sv_fps:
    type: int
    default: 20
    range: [20, 125]
    category: net
    description: "tick rate"
    archive: true
    secret: false
"""


# ---------------------------------------------------------------------------
# The bundled file is the reference customers see
# ---------------------------------------------------------------------------
class TestBundledDatabase:
    def test_default_path_resolves(self) -> None:
        path = default_database_path()
        assert path.is_file(), f"bundled cvars.yaml missing at {path}"

    def test_bundled_database_loads(self) -> None:
        db = load_cvar_database(default_database_path())
        assert isinstance(db, CvarDatabase)
        # This is the PUBLIC base: 674 cvars. It is the historical total
        # of the single pre-split file (685, see the git history of this
        # test for the full running tally from the 24 v0.1.0 cvars through
        # the mod v0.24.0 additions) MINUS the 12 private anti-cheat cvars
        # that were moved to the private edition overlay
        # (data/overlays/*/cvars.yaml) when the tool was split into a
        # public and a private edition (owner decision 2026-12-10), PLUS
        # the one public ban-list toggle vg_banlist that was added to the
        # anticheat category at the same time: 685 - 12 + 1 = 674.
        # The private add-on adds its 12 cvars back for the private
        # edition (covered by the private edition's own overlay test), so
        # the merged edition is byte-identical to the old single file plus
        # vg_banlist. Pinned on purpose: a lost entry must fail loudly.
        # Mod v0.25.0: + 2 fun cvars (fire support, drop self grace), + 6
        # aim-down-sights vg_fun_ads*, + 12 Juggernaut vg_mode_jug_*, + 35
        # Freeze Tag vg_mode_ft_*, + 65 Blueprint vg_mode_bp_*, + 1
        # vg_bot_freeze, - 3 dev cvars removed from the stable build
        # (vanguard_dev, vanguard_hitbox_debug, vanguard_diag_dump):
        # 674 + 121 - 3 = 792. Mod v0.25.2: + vg_tie_limit = 793.
        # Mod v0.25.3: + vg_map_ui_remap, vg_map_spotenemies = 795.
        assert len(db) == 795

    def test_bundled_database_categories(self) -> None:
        # The seven original ids (still used by scripts via
        # `list-cvars --category`) plus the ten ETLegacy tabs of 0.6
        # and the admin system tab of 0.7. The private anti-cheat tab
        # (order 18) is NOT here: it lives in the private edition overlay
        # and is checked by the private edition's own overlay test.
        db = load_cvar_database(default_database_path())
        cat_ids = {c.id for c in db.categories}
        assert cat_ids == {
            "identity", "network", "match", "hitbox", "anticheat", "fun",
            "security", "gameplay", "teams", "voting", "maps", "progress",
            "logging", "downloads", "bots", "system",
            "admin",
        }

    def test_vg_fun_subcvars_default_to_engine_values(self) -> None:
        # The mod ignores every vg_fun_* cvar while vg_fun=0 and uses its
        # engine constants instead; the database defaults must match them
        # so that a "default" config is byte-identical to cup behaviour.
        db = load_cvar_database(default_database_path())
        expected = {
            "vg_fun": 0,
            "vg_fun_falldmg_dmg_10": 10, "vg_fun_falldmg_dmg_15": 15,
            "vg_fun_falldmg_dmg_25": 25, "vg_fun_falldmg_dmg_50": 50,
            "vg_fun_falldmg_gib_health": -175,
            "vg_fun_falldmg_delta_short": 7.0, "vg_fun_falldmg_delta_10": 38.75,
            "vg_fun_falldmg_delta_15": 48.0, "vg_fun_falldmg_delta_25": 58.0,
            "vg_fun_falldmg_delta_50": 67.0, "vg_fun_falldmg_delta_die": 77.0,
            "vg_fun_falldmg_kb_10": 1000, "vg_fun_falldmg_kb_15": 1000,
            "vg_fun_falldmg_kb_25": 250, "vg_fun_falldmg_kb_50": 1000,
            "vg_fun_doublejump": 0, "vg_fun_doublejump_height": 270,
            "vg_fun_doublejump_classes": 0, "vg_fun_doublejump_stamina": 0,
            "vg_fun_fastreload_multiplier": 1.0,
        }
        for name, value in expected.items():
            assert db[name].default == value, name
            assert db[name].category == "fun", name

    def test_ads_cvars_match_the_mod_table(self) -> None:
        # Mod v0.25.0 aim down sights: type, default and range of each
        # cvar copied from the mod's one settings table
        # (src/game/bg_vg_ads.c s_vg_ads_defs), all archived. Pinned so a
        # typo in cvars.yaml cannot let the validator accept what the mod
        # silently clamps (or reject what it accepts).
        db = load_cvar_database(default_database_path())
        expected = {
            "vg_fun_ads":         ("bool",  0,   None),
            "vg_fun_ads_spread":  ("float", 0.6, (0.1, 1.0)),
            "vg_fun_ads_speed":   ("float", 0.6, (0.2, 1.0)),
            "vg_fun_ads_zoom":    ("float", 1.2, (1.0, 2.0)),
            "vg_fun_ads_time":    ("int",   200, (0, 1000)),
        }
        for name, (typ, default, rng) in expected.items():
            cvar = db[name]
            assert (cvar.type, cvar.default, cvar.archive, cvar.category) == (typ, default, True, "fun"), name
            if rng is not None:
                assert tuple(cvar.range) == rng, name
        weapons = db["vg_fun_ads_weapons"]
        # Bitmask of the live VG_ADS_GRP_* groups of mod v0.25.0
        # (bg_vg_ads.h "Sniper split"): 1 pistols, 2 SMGs, 4 engineer
        # rifles, 16 carried MG, 32 sniper rifles, 64 FG42. Bit 8 is
        # retired (the mod drops it), so it must NOT be a flag: the
        # validator then rejects it instead of writing a dead bit.
        # Default 1 + 2 + 4 + 16 = 23 (no sniper rifles, no FG42).
        assert weapons.type == "bitmask"
        assert [f.value for f in weapons.flags] == [1, 2, 4, 16, 32, 64]
        assert weapons.mask == 119 and weapons.default == 23 and weapons.archive
        # The mod accepts 0 (range 0..127) as "no weapon can aim"; the
        # zero label must say that, not "pistols only" (the dev-era rule).
        assert weapons.zero_label == "no weapon can aim"

    def test_v025_juggernaut_bot_freeze_and_removed_dev_cvars(self) -> None:
        # Mod v0.25.0: the 12 Juggernaut cvars (src/game/bg_vg_juggernaut.c
        # s_vg_jug_settings + the weapon word) with the mod's defaults and
        # clamp ranges; vg_bot_freeze (bit mask 0..7, not archived); and
        # the three dev cvars the stable build no longer has.
        db = load_cvar_database(default_database_path())
        jug = {
            "health": (250, (50, 5000)), "dmg_taken": (70, (5, 100)),
            "dmg_dealt": (150, (25, 1000)), "speed": (110, (50, 250)),
            "score_sec": (1, (0, 100)), "score_kill": (2, (0, 100)),
            "bounty": (5, (0, 100)), "winscore": (100, (0, 100000)),
            "startdelay": (5, (0, 60)), "minplayers": (2, (2, 64)),
            "maptime": (-1, (-1, 1440)),
        }
        for key, (default, rng) in jug.items():
            cvar = db[f"vg_mode_jug_{key}"]
            assert (cvar.type, cvar.default, tuple(cvar.range)) == ("int", default, rng), key
            assert cvar.archive and cvar.category == "fun" and cvar.since_version == "v0.25.0", key
        weapon = db["vg_mode_jug_weapon"]
        assert weapon.type == "enum" and weapon.default == "flamer"
        assert [o.value for o in weapon.options] == ["flamer", "mg", "panzer", "venom", "stock"]
        freeze = db["vg_bot_freeze"]
        assert freeze.type == "bitmask" and freeze.default == 0 and freeze.mask == 7
        assert not freeze.archive and freeze.category == "bots"
        for gone in ("vanguard_dev", "vanguard_hitbox_debug", "vanguard_diag_dump"):
            assert gone not in db, gone

    def test_bundled_categories_are_ordered(self) -> None:
        db = load_cvar_database(default_database_path())
        orders = [c.order for c in db.categories]
        assert orders == sorted(orders), "categories accessor is not order-sorted"

    def test_legacy_dict_shape(self) -> None:
        db = load_cvar_database(default_database_path())
        legacy = db.as_legacy_dict()
        # Spot-check the shape — full cross-validation against the live
        # CVARS happens in the M5 wiring tests.
        assert "sv_fps" in legacy
        assert legacy["sv_fps"]["type"] == "int"
        assert legacy["sv_fps"]["range"] == (20, 125)
        assert legacy["vanguard_netcode_profile"]["type"] == "enum"
        assert legacy["vanguard_netcode_profile"]["range"] == \
            ["cup", "public", "custom"]
        assert legacy["sv_hostname"]["range"] is None


# ---------------------------------------------------------------------------
# Schema rejection contract
# ---------------------------------------------------------------------------
class TestSchemaRejections:
    def test_minimal_valid_loads(self, tmp_path: Path) -> None:
        # Sanity: the minimal-valid fixture below must actually be valid,
        # otherwise the negative tests below are meaningless.
        path = _write_yaml(tmp_path, _MINIMAL)
        db = load_cvar_database(path)
        assert "sv_fps" in db

    def test_missing_file(self, tmp_path: Path) -> None:
        with pytest.raises(CvarDatabaseError, match="not found"):
            load_cvar_database(tmp_path / "does-not-exist.yaml")

    def test_invalid_yaml_syntax(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, "schema_version: 1\n  : invalid : :\n")
        with pytest.raises(CvarDatabaseError, match="not valid YAML"):
            load_cvar_database(path)

    def test_root_must_be_mapping(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, "- just\n- a\n- list\n")
        with pytest.raises(CvarDatabaseError, match="must be a mapping"):
            load_cvar_database(path)

    def test_wrong_schema_version(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, _MINIMAL.replace(
            "schema_version: 1", "schema_version: 2",
        ))
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)

    def test_unknown_top_level_field(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, _MINIMAL + "rogue_field: 1\n")
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)

    def test_cvar_references_unknown_category(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, _MINIMAL.replace(
            "category: net", "category: nonexistent",
        ))
        with pytest.raises(CvarDatabaseError, match="unknown category"):
            load_cvar_database(path)

    def test_int_default_outside_range(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, _MINIMAL.replace(
            "default: 20", "default: 9999",
        ))
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)

    def test_int_inverted_range(self, tmp_path: Path) -> None:
        path = _write_yaml(tmp_path, _MINIMAL.replace(
            "range: [20, 125]", "range: [125, 20]",
        ))
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)

    def test_float_default_outside_range(self, tmp_path: Path) -> None:
        yaml_text = """\
        schema_version: 1
        categories:
          - { id: net, label: "Net", order: 1 }
        cvars:
          mult:
            type: float
            default: 1.5
            range: [0.1, 1.0]
            category: net
            description: "mult"
            archive: true
            secret: false
        """
        path = _write_yaml(tmp_path, yaml_text)
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)

    def test_enum_default_not_in_options(self, tmp_path: Path) -> None:
        yaml_text = """\
        schema_version: 1
        categories:
          - { id: net, label: "Net", order: 1 }
        cvars:
          mode:
            type: enum
            default: missing
            options:
              - { value: a, label: "A" }
              - { value: b, label: "B" }
            category: net
            description: "mode"
            archive: true
            secret: false
        """
        path = _write_yaml(tmp_path, yaml_text)
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)

    def test_bool_default_not_zero_or_one(self, tmp_path: Path) -> None:
        yaml_text = """\
        schema_version: 1
        categories:
          - { id: net, label: "Net", order: 1 }
        cvars:
          flag:
            type: bool
            default: 7
            category: net
            description: "flag"
            archive: true
            secret: false
        """
        path = _write_yaml(tmp_path, yaml_text)
        with pytest.raises(CvarDatabaseError, match="schema validation"):
            load_cvar_database(path)


# ---------------------------------------------------------------------------
# Discriminated-union dispatch
# ---------------------------------------------------------------------------
class TestDiscriminatedUnion:
    def test_int_cvar_typed_as_intcvar(self) -> None:
        db = load_cvar_database(default_database_path())
        assert isinstance(db["sv_fps"], IntCvar)

    def test_enum_cvar_typed_as_enumcvar(self) -> None:
        db = load_cvar_database(default_database_path())
        cvar = db["vanguard_netcode_profile"]
        assert isinstance(cvar, EnumCvar)
        assert {o.value for o in cvar.options} == {"cup", "public", "custom"}
