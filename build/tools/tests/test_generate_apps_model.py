#!/usr/bin/env python3
"""Tests for generate_apps_model.py (no pytest required; also pytest-compatible).

Run: python3 test_generate_apps_model.py   (host or WSL)
Fixtures live in a temp dir: field-code Exec, NoDisplay=true,
Name[es] override, local override shadowing system, missing Exec.
"""
import hashlib
import importlib.util
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location(
    "generate_apps_model", HERE.parent / "generate_apps_model.py")
gen = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gen)


def write_desktop(directory, filename, body):
    directory.mkdir(parents=True, exist_ok=True)
    p = directory / filename
    p.write_text(body, encoding="utf-8")
    return p


def make_fixtures(root):
    system = Path(root) / "system"
    user = Path(root) / "user"
    write_desktop(system, "firefox-esr.desktop",
                  "[Desktop Entry]\nType=Application\nName=Firefox Web Browser\n"
                  "Name[es]=Navegador Firefox\nExec=firefox-esr %u\nIcon=firefox-esr\n"
                  "Categories=Network;WebBrowser;\nTerminal=false\n")
    write_desktop(system, "hidden-app.desktop",
                  "[Desktop Entry]\nType=Application\nName=Oculta\nExec=hidden-bin\nNoDisplay=true\n")
    write_desktop(system, "broken.desktop",
                  "[Desktop Entry]\nType=Application\nName=SinExec\nIcon=broken\n")
    write_desktop(system, "coder.desktop",
                  "[Desktop Entry]\nType=Application\nName=Coder\nExec=code %F --icon-name=%i 100%% %c\n")
    write_desktop(system, "dolphin.desktop",
                  "[Desktop Entry]\nType=Application\nName=Dolphin\nExec=dolphin %u\nCategory=System;FileTools;\nCategories=System;FileTools;\n")
    write_desktop(user, "dolphin.desktop",
                  "[Desktop Entry]\nType=Application\nName=Archivos Sofia\nExec=sofia-files\nIcon=system-file-manager\nCategories=System;\n")
    return system, user


def test_field_codes():
    with tempfile.TemporaryDirectory() as td:
        system, user = make_fixtures(td)
        apps = {a["id"]: a for a in gen.collect([system, user])}
        assert apps["firefox-esr"]["argv"] == ["firefox-esr"], apps["firefox-esr"]
        coder = apps["coder"]["argv"]
        # %F dropped, --icon-name=%i -> --icon-name=, %% -> %, %c -> Name
        assert coder == ["code", "--icon-name=", "100%", "Coder"], coder
        assert apps["firefox-esr"]["name_es"] == "Navegador Firefox"
        assert apps["firefox-esr"]["icon"] == "firefox-esr"
        assert apps["firefox-esr"]["categories"] == ["Network", "WebBrowser"]
        assert apps["firefox-esr"]["terminal"] is False
    print("PASS test_field_codes")


def test_nodisplay_and_missing_exec_skipped():
    with tempfile.TemporaryDirectory() as td:
        system, user = make_fixtures(td)
        ids = [a["id"] for a in gen.collect([system, user])]
        assert "hidden-app" not in ids, ids
        assert "broken" not in ids, ids
    print("PASS test_nodisplay_and_missing_exec_skipped")


def test_local_override_shadows_system():
    with tempfile.TemporaryDirectory() as td:
        system, user = make_fixtures(td)
        apps = {a["id"]: a for a in gen.collect([system, user])}
        assert apps["dolphin"]["name"] == "Archivos Sofia"
        assert apps["dolphin"]["argv"] == ["sofia-files"]
    print("PASS test_local_override_shadows_system")


def test_sorted_and_deterministic():
    with tempfile.TemporaryDirectory() as td:
        system, user = make_fixtures(td)
        m1 = gen.build_model([system, user])
        r1 = gen.render(m1)
        r2 = gen.render(gen.build_model([system, user]))
        assert r1 == r2, "render not deterministic"
        ids = [a["id"] for a in m1["apps"]]
        assert ids == sorted(ids), ids
        assert m1["count"] == len(m1["apps"]) == 3, m1["count"]  # firefox, coder, dolphin
        h = hashlib.sha256(r1.encode("utf-8")).hexdigest()
        print("INFO deterministic sha256=%s count=%d ids=%s" % (h, m1["count"], ",".join(ids)))
    print("PASS test_sorted_and_deterministic")


def test_cli_rerun_byte_identical():
    with tempfile.TemporaryDirectory() as td:
        system, user = make_fixtures(td)
        out1, out2 = Path(td) / "a.json", Path(td) / "b.json"
        assert gen.main([str(system), str(out1), "--user-dir", str(user)]) == 0
        assert gen.main([str(system), str(out2), "--user-dir", str(user)]) == 0
        b1, b2 = out1.read_bytes(), out2.read_bytes()
        assert b1 == b2, "CLI rerun bytes differ"
        print("INFO cli sha256=%s bytes=%d" % (hashlib.sha256(b1).hexdigest(), len(b1)))
    print("PASS test_cli_rerun_byte_identical")


if __name__ == "__main__":
    test_field_codes()
    test_nodisplay_and_missing_exec_skipped()
    test_local_override_shadows_system()
    test_sorted_and_deterministic()
    test_cli_rerun_byte_identical()
    print("ALL TESTS PASS")
    sys.exit(0)
