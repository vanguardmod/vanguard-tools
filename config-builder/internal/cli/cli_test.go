// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 VanguardMod Project Contributors

package cli

import (
	"bytes"
	"os"
	"strings"
	"testing"
)

// Without a subcommand the CGO-free build (RunGUI == nil) explains that
// it has no GUI, in the resolved language, and exits non-zero.
func TestNoGUIMessage(t *testing.T) {
	saved := RunGUI
	RunGUI = nil
	defer func() { RunGUI = saved }()
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	for lang, want := range map[string]string{"en": "has no GUI", "de": "hat keine GUI"} {
		var out, errw bytes.Buffer
		if rc := Run([]string{"--lang", lang}, Options{Stdout: &out, Stderr: &errw}); rc != ExitIO {
			t.Errorf("%s: rc %d", lang, rc)
		}
		if !strings.Contains(errw.String(), want) {
			t.Errorf("%s: %q", lang, errw.String())
		}
	}
}

func TestRunGUIHook(t *testing.T) {
	saved := RunGUI
	defer func() { RunGUI = saved }()
	got := "unset"
	RunGUI = func(lang string) int { got = lang; return 7 }
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	var out, errw bytes.Buffer
	if rc := Run(nil, Options{Stdout: &out, Stderr: &errw}); rc != 7 || got != "" {
		t.Errorf("rc %d lang %q", rc, got)
	}
	if rc := Run([]string{"--lang", "de"}, Options{Stdout: &out, Stderr: &errw}); rc != 7 || got != "de" {
		t.Errorf("rc %d lang %q", rc, got)
	}
}

func TestPathHelpers(t *testing.T) {
	for in, want := range map[string]string{"x.DB": ".DB", ".db": "", "a/b.cfg": ".cfg", "noext": "", "x.": ""} {
		if got := pySuffix(in); got != want {
			t.Errorf("suffix %q = %q", in, got)
		}
	}
	for in, want := range map[string]string{"x.cfg": ".", "a/b.cfg": "a", "/x": "/"} {
		if got := pyParent(in); got != want {
			t.Errorf("parent %q = %q", in, got)
		}
	}
}

// --edition (added 2026-12-13 for parity with the Python CLI) works
// before and after the subcommand, takes any NAME, and exports the
// choice as VGCB_EDITION like Python's main(). The Go build embeds no
// overlay, so every edition lists exactly the public cvars: the output
// with --edition must equal the output without it.
func TestEditionFlag(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	t.Setenv("VGCB_EDITION", "")
	run := func(args ...string) (int, string, string) {
		var out, errw bytes.Buffer
		rc := Run(args, Options{Stdout: &out, Stderr: &errw})
		return rc, out.String(), errw.String()
	}
	rc, base, _ := run("list-cvars", "--category", "anticheat")
	if rc != ExitSuccess || base == "" {
		t.Fatalf("base list-cvars: rc %d out %q", rc, base)
	}
	if got := os.Getenv("VGCB_EDITION"); got != "public" {
		t.Errorf("no --edition: VGCB_EDITION %q, want public", got)
	}
	for _, args := range [][]string{
		{"--edition", "public", "list-cvars", "--category", "anticheat"},
		{"list-cvars", "--edition", "someprivate", "--category", "anticheat"},
		{"--edition=other", "list-cvars", "--category", "anticheat"},
	} {
		rc, out, errw := run(args...)
		if rc != ExitSuccess || out != base {
			t.Errorf("%v: rc %d stderr %q, output differs from the public base", args, rc, errw)
		}
	}
	if got := os.Getenv("VGCB_EDITION"); got != "other" {
		t.Errorf("VGCB_EDITION %q, want the last --edition (other)", got)
	}
	// A missing NAME is an argparse error (exit 2), as in Python.
	if rc, _, errw := run("list-cvars", "--edition"); rc != ExitValidation || !strings.Contains(errw, "--edition") {
		t.Errorf("missing NAME: rc %d stderr %q", rc, errw)
	}
}
