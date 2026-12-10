# Edition overlays

This directory holds **private edition overlays** for the config-builder.
Each sub-directory is one overlay: a `cvars.yaml`-shaped file (and an
optional `locale/<lang>.yaml`) whose categories, cvars and
`not_configurable` entries are **merged on top of** the public base
database (`../cvars.yaml`) when the matching edition is selected.

The public build loads none of them. An overlay is loaded only when the
edition switch points at it:

- `--edition <name>` or `VGCB_EDITION=<name>` loads the bundled overlay
  in `overlays/<name>/`;
- `VGCB_EXTENSION_DIR=/path/to/overlays` loads every sub-directory of an
  external overlays root that contains a `cvars.yaml`.

Overlays are **additive**: they may add new categories/cvars/reasons but
must not redefine anything the public base already declares. The merged
result is validated by the same schema as the base
(`../../../../docs/CVAR_DATABASE_SCHEMA.md`, section "Edition overlays").

Overlays are **private** and are shipped only to verified admins. The
public packaging (setuptools `package-data`, the PyInstaller spec and the
Go `go:embed` globs) deliberately does **not** include this directory, so
no overlay is shipped in a public build.

---

# Editionen-Overlays (Deutsch)

Dieses Verzeichnis enthält **private Editionen-Overlays** für den
Config-Builder. Jedes Unterverzeichnis ist ein Overlay: eine Datei im
Format von `cvars.yaml` (und optional `locale/<lang>.yaml`), deren
Kategorien, Cvars und `not_configurable`-Einträge **auf die öffentliche
Basis-Datenbank** (`../cvars.yaml`) aufgesetzt werden, sobald die
passende Edition gewählt ist.

Der öffentliche Build lädt keines davon. Ein Overlay wird nur geladen,
wenn der Editions-Schalter darauf zeigt:

- `--edition <name>` bzw. `VGCB_EDITION=<name>` lädt das mitgelieferte
  Overlay in `overlays/<name>/`;
- `VGCB_EXTENSION_DIR=/pfad/zu/overlays` lädt jedes Unterverzeichnis
  eines externen Overlay-Wurzelverzeichnisses, das ein `cvars.yaml`
  enthält.

Overlays sind **additiv**: Sie dürfen neue Kategorien/Cvars/Gründe
hinzufügen, aber nichts überschreiben, was die öffentliche Basis bereits
definiert. Das zusammengeführte Ergebnis wird vom selben Schema geprüft
wie die Basis.

Overlays sind **privat** und werden nur an verifizierte Admins
ausgeliefert. Das öffentliche Packaging (setuptools `package-data`, die
PyInstaller-Spec und die `go:embed`-Globs) schließt dieses Verzeichnis
bewusst **nicht** ein, sodass in einem öffentlichen Build kein Overlay
mitgeliefert wird.
