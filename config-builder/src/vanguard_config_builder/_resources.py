# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 wahke
# SPDX-FileCopyrightText: 2026 VanguardMod Project Contributors
"""Bundle-aware paths to the YAML data files and the GUI brand assets.

Two execution contexts need different lookups:

* **Source / editable / wheel install** — the data files ship as
  package data inside ``vanguard_config_builder/data/``. We can find
  them via ``Path(__file__).parent``.

* **PyInstaller --onefile bundle** — at runtime the bundle extracts
  to a temp directory exposed as ``sys._MEIPASS``. The release
  workflow's ``pyinstaller --add-data`` puts the data files at
  ``sys._MEIPASS/vanguard_config_builder/data/``.

Both core/cvar_database.py and core/profiles.py call into the
helpers below so the path resolution happens in exactly one place.

The GUI's brand images (``assets/`` — VanguardMod emblem PNGs and the
Windows ``favicon.ico``, used for the window icon and the About
dialog) resolve the same way: package data for pip installs, an extra
``--add-data`` for the PyInstaller bundles. They are plain files, not
importlib.resources lookups, because Tk wants a real filesystem path
(``PhotoImage(file=...)`` / ``iconbitmap``) and a zipped install is
not a supported layout for this tool anyway.
"""

from __future__ import annotations

import os
import sys
from collections.abc import Mapping
from pathlib import Path

# ---------------------------------------------------------------------------
# Editions / overlays (public / private edition split, 2026-12-10)
# ---------------------------------------------------------------------------
# The tool ships in two editions, mirroring the mod's public / private
# overlay split:
#
#   * PUBLIC (default) — loads only the base data (cvars.yaml, profiles,
#     locale/de.yaml) and carries none of the mod's private, admin-only
#     details. This is what the public server-tools repo ships.
#   * A PRIVATE edition — loads the base AND one or more private add-on
#     directories merged on top, which add extra categories, cvars and
#     their translations. The overlay files live under data/overlays/
#     for now but are shipped only to verified admins; the public build
#     never loads them unless the switch below is set.
#
# How the edition is selected (mirrors the mod's extension-dir idea):
#
#   * VGCB_EXTENSION_DIR  — path to an *external* overlays root. Every
#     immediate sub-directory that contains a ``cvars.yaml`` is merged,
#     in sorted order. This is how an overlay is loaded once its files
#     have been moved OUT of the public repo and shipped separately.
#   * VGCB_EDITION=<name> — load the *bundled* overlay that sits in
#     data/overlays/<name>/ (handy for a dedicated private-edition build
#     that bundles the overlay). The CLI ``--edition`` flag sets this.
#
# Default (neither set, or VGCB_EDITION=public): no overlay, i.e. the
# public tool. Nothing here names a particular edition beyond the
# directory name of a bundled overlay, so adding further private
# editions later only means dropping another sub-directory under
# data/overlays/.
ENV_EDITION = "VGCB_EDITION"
ENV_EXTENSION_DIR = "VGCB_EXTENSION_DIR"
PUBLIC_EDITION = "public"


def _bundle_root() -> Path:
    """Directory that holds the bundled ``data/`` subtree.

    Returns ``Path(sys._MEIPASS) / "vanguard_config_builder"`` when
    running from a PyInstaller bundle, or the package directory
    (``Path(__file__).parent``) when running from source.
    """
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        return Path(meipass) / "vanguard_config_builder"
    return Path(__file__).resolve().parent


def cvars_yaml_path() -> Path:
    """Absolute path to the bundled ``cvars.yaml``."""
    return _bundle_root() / "data" / "cvars.yaml"


def profiles_dir() -> Path:
    """Absolute path to the bundled ``data/profiles/`` directory."""
    return _bundle_root() / "data" / "profiles"


def locale_dir() -> Path:
    """Absolute path to the bundled ``data/locale/`` directory.

    Holds one ``<lang>.yaml`` translation catalogue per non-English
    language (currently only ``de.yaml``; English is the source
    language and needs no file). Resolved like the other data files so
    the PyInstaller bundles find it via ``--add-data`` (see the build
    and release workflows) and pip installs via package data.
    """
    return _bundle_root() / "data" / "locale"


def overlays_dir() -> Path:
    """Absolute path to the bundled ``data/overlays/`` directory.

    Holds one sub-directory per private edition overlay. Each overlay
    sub-directory has a ``cvars.yaml`` (merged into the cvar database)
    and an optional ``locale/<lang>.yaml`` (merged into the translation
    catalogue). The public build never reads this directory unless the
    edition switch selects an overlay — see ``active_overlay_dirs``.
    """
    return _bundle_root() / "data" / "overlays"


def active_overlay_dirs(
    edition: str | None = None,
    env: Mapping[str, str] | None = None,
) -> list[Path]:
    """Overlay directories to merge onto the base, in apply order.

    Empty for the public (default) edition. See the module docstring for
    the two switches. ``edition`` lets a caller (the CLI ``--edition``
    flag) force one without touching the environment; ``None`` falls
    back to ``$VGCB_EDITION``.

    Each returned path is a directory expected to contain a
    ``cvars.yaml`` (and optionally ``locale/<lang>.yaml``). Directories
    that do not exist are dropped, so a stale switch never crashes the
    tool — it just loads the public base.
    """
    env = os.environ if env is None else env

    # 1. External overlays root (VGCB_EXTENSION_DIR): every immediate
    #    sub-directory that carries a cvars.yaml, sorted by name so the
    #    merge order is stable and reproducible.
    ext = env.get(ENV_EXTENSION_DIR)
    if ext:
        root = Path(ext)
        if root.is_dir():
            subs = sorted(
                p for p in root.iterdir()
                if p.is_dir() and (p / "cvars.yaml").is_file()
            )
            if subs:
                return subs
        # An external root that is set but empty/missing: fall through
        # to the edition switch rather than silently loading nothing
        # different, so a typo'd path behaves like "no overlay".

    # 2. Bundled overlay selected by edition (VGCB_EDITION / --edition).
    name = (edition or env.get(ENV_EDITION) or PUBLIC_EDITION).strip().lower()
    if name and name != PUBLIC_EDITION:
        candidate = overlays_dir() / name
        if (candidate / "cvars.yaml").is_file():
            return [candidate]

    return []


def active_overlay_cvar_files(
    edition: str | None = None,
    env: Mapping[str, str] | None = None,
) -> list[Path]:
    """The ``cvars.yaml`` of every active overlay (see ``active_overlay_dirs``)."""
    return [d / "cvars.yaml" for d in active_overlay_dirs(edition, env)]


# Brand assets shipped in ``assets/``. Copied from the website repo's
# generated brand set (public/images/brand/, made from the master logo
# docs/images/logo.png in the docs repo) — re-copy from there when the
# logo changes instead of editing these files by hand:
#   emblem-128.png  logo at the top of the About dialog
#   emblem-64.png   window icon (larger size for task switchers / docks)
#   favicon-32.png  window icon (title bar size; shield-only crop that
#                   stays readable that small)
#   favicon.ico     16/32/48 icon for Windows title bars (iconbitmap)
# Kept as a tuple so the tests can check every listed file really ships.
BRAND_ASSETS: tuple[str, ...] = (
    "emblem-128.png",
    "emblem-64.png",
    "favicon-32.png",
    "favicon.ico",
)


def assets_dir() -> Path:
    """Absolute path to the bundled ``assets/`` directory (brand images)."""
    return _bundle_root() / "assets"


def asset_path(name: str) -> Path:
    """Absolute path to one bundled asset file, e.g. ``"emblem-128.png"``.

    Only builds the path — callers decide what a missing file means
    (the GUI treats it as "no logo" and carries on, see
    ``gui/branding.py``), so nothing here raises.
    """
    return assets_dir() / name
