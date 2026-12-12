#!/usr/bin/env python3
"""Tests host+guest de sofia_ops.py y sofia_pack.py (sin pytest obligatorio).

Run: python3 test_sofia.py   (desde cualquier cwd)
Carga los módulos shipped en
build/config/includes.chroot/usr/share/sofia/tools/.
"""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent.parent / "config/includes.chroot/usr/share/sofia/tools"
FAILS = []


def load(name):
    spec = importlib.util.spec_from_file_location(name, TOOLS / (name + ".py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


ops = load("sofia_ops")
pack = load("sofia_pack")


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def test_validate_rejects():
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        bad = [
            {"op": "write_file", "path": "/etc/passwd", "content": "x"},
            {"op": "write_file", "path": "../fuera.txt", "content": "x"},
            {"op": "write_file", "path": str(home / "a.txt"), "content": "x" * 40000},
            {"op": "kwriteconfig", "file": str(home / ".config/kdeglobals"),
             "group": "General", "key": "ColorScheme", "value": "BreezeDark"},
            {"op": "kwriteconfig", "file": "/usr/share/x/file.rc",
             "group": "G", "key": "K", "value": "V"},
            {"op": "plasma_apply", "tool": "shell", "arg": "rm -rf /"},
            {"op": "run_helper", "name": "shell", "args": {}},
            {"op": "write_file", "path": str(home / ".ssh/id_rsa"), "content": "x"},
            {"op": "write_file", "path": str(home / ".env"), "content": "x"},
        ]
        for i, b in enumerate(bad):
            v = ops.validate_proposal({"ops": [b]}, home)
            check(not v["ok"], "validate rechaza caso %d (%s)" % (i, b["op"]))
        good = {"ops": [
            {"op": "mkdir", "path": str(home / "Descargas")},
            {"op": "kwriteconfig", "file": str(home / "Descargas/.directory"),
             "group": "Desktop Entry", "key": "Icon", "value": str(home / "icon.png")},
            {"op": "write_file", "path": str(home / "apps/nota.qml"), "content": "// hola"},
            {"op": "plasma_apply", "tool": "colorscheme", "arg": "BreezeDark"},
            {"op": "sofia_config", "patch": {"dock": {"position": "bottom"}}},
            {"op": "run_helper", "name": "make_icon",
             "args": {"dest": str(home / "icon.png"), "color": "verde", "letter": "G"}},
        ]}
        v = ops.validate_proposal(good, home)
        check(v["ok"], "validate acepta propuesta buena: %s" % v["errors"])


def test_apply_undo():
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        (home / "Descargas").mkdir()
        direct = home / "Descargas/.directory"
        direct.write_text("[Desktop Entry]\nIcon=folder\n", encoding="utf-8")
        prop = {"ops": [
            {"op": "kwriteconfig", "file": str(direct), "group": "Desktop Entry",
             "key": "Icon", "value": str(home / "icons/folder-green.png")},
            {"op": "run_helper", "name": "make_icon",
             "args": {"dest": str(home / "icons/folder-green.png"), "color": "verde"}},
            {"op": "run_helper", "name": "make_wallpaper",
             "args": {"dest": str(home / "fondo.png"), "colors": ["#FF8C42", "#7A3FF2"]}},
            {"op": "write_file", "path": str(home / ".local/share/sofia/apps/genesis-gastos.qml"),
             "content": "// GenesisGastos\n"},
            {"op": "sofia_config", "patch": {"dock": {"position": "bottom"}}},
        ]}
        v = ops.validate_proposal(prop, home)
        check(v["ok"], "apply: validate ok %s" % v["errors"])
        r = ops.apply_ops(v["ops"], home)
        check(r["ok"], "apply ok: %s" % r["results"])
        check("Icon=%s" % (home / "icons/folder-green.png") in direct.read_text(encoding="utf-8"),
              ".directory con Icon verde aplicado")
        check((home / "icons/folder-green.png").is_file(), "icono generado existe")
        check((home / "fondo.png").is_file(), "wallpaper generado existe")
        check((home / ".local/share/sofia/apps/genesis-gastos.qml").is_file(), "app escrita existe")
        check(json.loads((home / ".config/sofia/shell.json").read_text(encoding="utf-8"))["dock"]["position"] == "bottom",
              "sofia_config aplicado")
        snap = Path(r["snapshot"])
        check((snap / "manifest.json").is_file(), "manifest snapshot existe")
        u = ops.undo_snapshot(snap, home)
        check(u["ok"], "undo ok: %s" % u["notes"])
        check("Icon=folder" in direct.read_text(encoding="utf-8")
              and "folder-green" not in direct.read_text(encoding="utf-8"),
              ".directory revertido a Icon=folder")
        check(not (home / ".local/share/sofia/apps/genesis-gastos.qml").exists(),
              "app creada borrada tras undo")
        check(not (home / "icons/folder-green.png").exists(), "icono creado borrado tras undo")
        check(not (home / ".config/sofia/shell.json").exists(), "shell.json creado borrado tras undo")


def test_pack_roundtrip():
    with tempfile.TemporaryDirectory() as td:
        base = Path(td)
        src = base / "oc"
        (src / "skills/demo").mkdir(parents=True)
        (src / "skills/demo/SKILL.md").write_text("# Demo\nUsa ops JSON.\n", encoding="utf-8")
        secret = "sk-FAKESECRET1234567890"
        cfg = {
            "model": "anthropic/claude-x",
            "apiKey": secret,
            "plugin": ["some-plugin@1.0"],
            "agent": {"mia": {"description": "x"}},
            "mcp": {
                "srv-npx": {"command": ["npx", "-y", "some-mcp"], "env": {"TOKEN": secret}},
                "srv-win": {"command": ["C:\\tools\\mcp.exe"]},
                "srv-remoto": {"url": "https://example.com/mcp"},
            },
        }
        (src / "opencode.json").write_text(json.dumps(cfg), encoding="utf-8")
        outzip = base / "test.sofia-pack.zip"
        r = pack.do_export(src, outzip, plan_only=False)
        check(r["ok"], "pack export ok")
        with zipfile.ZipFile(outzip) as z:
            joined = b"".join(z.read(n) for n in z.namelist())
        check(secret.encode() not in joined, "secreto AUSENTE del zip")
        check(b"<REDACTED>" in joined, "hay redaction en el zip")
        with zipfile.ZipFile(outzip) as z:
            names = z.namelist()
            check("skills/demo/SKILL.md" in names, "skill en el zip")
            man = json.loads(z.read("manifest.json").decode("utf-8"))
        check(man["redacted"] is True, "manifest redacted:true")
        check(man["plugins"] and man["plugins"][0]["status"].startswith("inactive"),
              "plugin manifest-only inactivo")
        check(any(m["name"] == "srv-win" and not m["portable"] for m in man["mcp"]),
              "MCP windows marcado no portable")

        home2 = base / "home2"
        home2.mkdir()
        plan = pack.build_plan(outzip, home2)
        check(plan["ok"], "pack plan ok: %s" % plan.get("error"))
        check(any(m["name"] == "srv-npx" and m["permission"] == "ask" for m in plan["mcp_plan"]),
              "MCP portable queda permission ask en el plan")
        applied = pack.do_import(outzip, home2, apply=True)
        check(applied["applied"], "pack import apply ok: %s" % applied.get("notes"))
        check((home2 / ".config/opencode/skills/demo/SKILL.md").is_file(),
              "skill importada en destino")
        ucfg = json.loads((home2 / ".config/opencode/opencode.json").read_text(encoding="utf-8"))
        check("srv-npx" in ucfg.get("mcp", {}), "MCP portable fusionado")
        check(ucfg["mcp"]["srv-npx"].get("_sofia_permission") == "ask", "MCP fusionado con ask")
        check("srv-win" not in ucfg.get("mcp", {}), "MCP windows NO fusionado")
        check("plugin" not in ucfg, "plugin NO activado en config destino")
        check(secret not in (home2 / ".config/opencode/opencode.json").read_text(encoding="utf-8"),
              "secreto ausente en destino")

        # traversal zip rechazado
        evil = base / "evil.zip"
        with zipfile.ZipFile(evil, "w") as z:
            z.writestr("../evil.txt", "x")
            z.writestr("manifest.json", json.dumps({"skills": [], "mcp": {}, "plugins": []}))
        plan2 = pack.build_plan(evil, home2)
        check(not plan2["ok"], "zip traversal rechazado")

        # export --plan no escribe
        out2 = base / "nope.zip"
        plan3 = pack.do_export(src, None, plan_only=True)
        check(plan3["mode"] == "plan" and not out2.exists(), "export plan no escribe zip")


def test_cli():
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        env = dict(os.environ, HOME=str(home))
        prop = {"ops": [{"op": "mkdir", "path": str(home / "NuevaCarpeta")}]}
        r = subprocess.run([sys.executable, str(TOOLS / "sofia_ops.py"), "validate", "-"],
                           input=json.dumps(prop), capture_output=True, text=True, env=env)
        check(r.returncode == 0 and json.loads(r.stdout)["ok"], "CLI validate stdin ok")
        r2 = subprocess.run([sys.executable, str(TOOLS / "sofia_ops.py"), "apply", "-"],
                            input=json.dumps(prop), capture_output=True, text=True, env=env)
        check(r2.returncode == 0 and (home / "NuevaCarpeta").is_dir(), "CLI apply crea carpeta")
        r3 = subprocess.run([sys.executable, str(TOOLS / "sofia_ops.py"), "undo", "--last"],
                            capture_output=True, text=True, env=env)
        check(r3.returncode == 0, "CLI undo --last ok: %s" % r3.stdout[-300:])


def test_undo_skips_pack_snapshot():
    # Bug real guest boot1: el snapshot del pack (pack-<ts>) quedaba como
    # "ultimo" y undo --last fallaba con "sin manifest.json".
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        prop = {"ops": [{"op": "write_file", "path": str(home / "x.txt"), "content": "hola"}]}
        v = ops.validate_proposal(prop, home)
        r = ops.apply_ops(v["ops"], home)
        check(r["ok"] and (home / "x.txt").is_file(), "undo-skip-pack: apply inicial ok")
        pack_snap = home / ".local/share/sofia/snapshots/pack-20990101-000000"
        (pack_snap / "files").mkdir(parents=True)
        (pack_snap / "manifest.json").write_text(
            json.dumps({"type": "sofia-pack-import", "notes": []}), encoding="utf-8")
        last = ops.last_snapshot(home)
        check(last is not None and "pack-" not in last.name,
              "undo-skip-pack: last_snapshot saltea el del pack (%s)" % (last and last.name))
        u = ops.undo_snapshot(last, home)
        check(u["ok"] and not (home / "x.txt").exists(),
              "undo-skip-pack: undo --last deshace la op y borra x.txt")


def test_undo_progresses():
    # Bug real guest boot2: undo --last repetia el mismo snapshot porque
    # nadie lo marcaba consumido; la .directory nunca volvia.
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        for name in ("uno.txt", "dos.txt"):
            prop = {"ops": [{"op": "write_file", "path": str(home / name), "content": name}]}
            r = ops.apply_ops(ops.validate_proposal(prop, home)["ops"], home)
            assert r["ok"]
        check((home / "uno.txt").is_file() and (home / "dos.txt").is_file(),
              "undo-progress: ambos creados")
        u1 = ops.undo_snapshot(ops.last_snapshot(home), home)
        check(u1["ok"] and not (home / "dos.txt").exists() and (home / "uno.txt").is_file(),
              "undo-progress: 1er undo borra dos.txt, deja uno.txt")
        u2 = ops.undo_snapshot(ops.last_snapshot(home), home)
        check(u2["ok"] and not (home / "uno.txt").exists(),
              "undo-progress: 2do undo borra uno.txt")
        check(ops.last_snapshot(home) is None, "undo-progress: no quedan snapshots")


def test_teach_imitate():
    # Imiar una tarea enseñada (determinista): home A enseña, home B imita.
    with tempfile.TemporaryDirectory() as td:
        base = Path(td)
        home_a = base / "homeA"
        (home_a / "Descargas").mkdir(parents=True)
        (home_a / "Documentos").mkdir(parents=True)
        (home_a / "Descargas/a.pdf").write_text("%PDF fake a\n", encoding="utf-8")
        (home_a / "Descargas/b.pdf").write_text("%PDF fake b\n", encoding="utf-8")
        (home_a / "Descargas/nota.txt").write_text("no tocar\n", encoding="utf-8")
        start = ops.teach_start(home_a, "organiza facturas")
        check(start["ok"] and start["files"] >= 3, "teach: baseline ok %s" % start)
        # tarea del usuario (simulada): mover pdfs a Facturas + carpeta verde
        (home_a / "Documentos/Facturas").mkdir()
        (home_a / "Descargas/a.pdf").rename(home_a / "Documentos/Facturas/a.pdf")
        (home_a / "Descargas/b.pdf").rename(home_a / "Documentos/Facturas/b.pdf")
        direct = home_a / "Descargas/.directory"
        direct.write_text("[Desktop Entry]\nIcon=%s\n" % (home_a / ".local/share/sofia/icons/folder-green.png"),
                          encoding="utf-8")
        # el icono creado por fuera (binario) -> debe generalizarse a make_icon
        ops.helper_make_icon({"dest": str(home_a / ".local/share/sofia/icons/folder-green.png"),
                              "color": "verde", "letter": "F"}, home_a)
        prev = ops.teach_stop(home_a, Path(start["teach_dir"]), "organiza facturas", save=False)
        check(prev["ok"], "teach: stop preview ok %s" % {k: prev.get(k) for k in ("ok", "error")})
        check(prev["skill_id"] == "ensenada-organiza-facturas", "teach: slug %s" % prev["skill_id"])
        check(prev["context_rel"] == "Descargas", "teach: contexto Descargas (%s)" % prev["context_rel"])
        kinds = [o["op"] for o in prev["ops"]]
        check("move_file" in kinds and "mkdir" in kinds and "kwriteconfig" in kinds
              and "run_helper" in kinds, "teach: ops generalizadas %s" % kinds)
        mv = [o for o in prev["ops"] if o["op"] == "move_file"][0]
        check(mv["from"].startswith("{{CARPETA}}/") and "Documentos/Facturas" in mv["to"],
              "teach: placeholders en move %s" % mv)
        check(not (home_a / ".config/opencode/skills/ensenada-organiza-facturas").exists(),
              "teach: preview NO guarda todavia")
        saved = ops.teach_save(home_a, Path(start["teach_dir"]))
        skill_dir = home_a / ".config/opencode/skills/ensenada-organiza-facturas"
        check(saved["ok"] and (skill_dir / "SKILL.md").is_file() and (skill_dir / "receta.json").is_file(),
              "teach: save crea SKILL+receta")

        # Home B: imitar en otra carpeta
        home_b = base / "homeB"
        (home_b / "Descargas").mkdir(parents=True)
        (home_b / "Documentos").mkdir(parents=True)
        (home_b / ".config/opencode/skills").mkdir(parents=True)
        import shutil as _sh
        _sh.copytree(skill_dir, home_b / ".config/opencode/skills/ensenada-organiza-facturas")
        (home_b / "Descargas/x.pdf").write_text("%PDF x\n", encoding="utf-8")
        (home_b / "Descargas/y.pdf").write_text("%PDF y\n", encoding="utf-8")
        (home_b / "Descargas/nota.txt").write_text("no tocar B\n", encoding="utf-8")
        prev2 = ops.imitate_skill(home_b, "ensenada-organiza-facturas", str(home_b / "Descargas"))
        check(prev2["ok"], "imitate: preview ok %s" % prev2.get("errors"))
        done = ops.imitate_skill(home_b, "ensenada-organiza-facturas", str(home_b / "Descargas"), apply=True)
        check(done.get("applied"), "imitate: apply ok %s" % done.get("results"))
        check((home_b / "Documentos/Facturas/x.pdf").is_file() and (home_b / "Documentos/Facturas/y.pdf").is_file(),
              "imitate: pdfs movidos a Facturas")
        check((home_b / "Descargas/nota.txt").is_file() and not (home_b / "Descargas/x.pdf").exists(),
              "imitate: nota intacta, origenes movidos")
        dtext = (home_b / "Descargas/.directory").read_text(encoding="utf-8")
        check(str(home_b) in dtext and "folder-green.png" in dtext, "imitate: .directory verde en B")
        check((home_b / ".local/share/sofia/icons/folder-green.png").is_file(), "imitate: icono creado en B")
        # undo restaura
        snap = Path(done["snapshot"])
        u = ops.undo_snapshot(snap, home_b)
        check(u["ok"] and (home_b / "Descargas/x.pdf").is_file()
              and not (home_b / "Descargas/.directory").exists(),
              "imitate: undo restaura origenes y quita .directory")
        # validate rechaza move fuera de casa
        bad = ops.validate_proposal({"ops": [{"op": "move_file", "from": "/etc/hosts", "to": str(home_b / "x")}]}, home_b)
        check(not bad["ok"], "move_file: rechaza origen en /etc")


if __name__ == "__main__":
    test_validate_rejects()
    test_apply_undo()
    test_pack_roundtrip()
    test_cli()
    test_undo_skips_pack_snapshot()
    test_undo_progresses()
    test_teach_imitate()
    print("TOTAL FALLAS: %d" % len(FAILS))
    sys.exit(1 if FAILS else 0)
