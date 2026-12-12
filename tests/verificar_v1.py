#!/usr/bin/env python3
"""Genesis/SofIA v1 — verificación automática (Task 11, Step 1).

Comprueba, sin modificar nada:
  1. build/genesis.iso existe y supera 300 MB.
  2. Las seis apps propias tienen su .desktop en el árbol
     (sofia-archivos/ajustes/fotos/reloj/calculadora/notas).
     Ubicación real del árbol: build/config/includes.chroot/...
     (se acepta también config/includes.chroot/... si el árbol se mueve).
  3. docs/guia-usuario.md existe.
  4. Suites: compat/ios/tests y build/tools/tests
     (test_generate_apps_model.py y test_sofia.py si están).
     pytest si está disponible; si no, unittest discovery (se imprime el modo).
     Cada suite corre con TIMEOUT de 240 s: pasado ese tiempo se reporta
     como FAIL (TIMEOUT) y se sigue — nunca se cuelga. (Un test PWA tocó
     red >10 min en revisión: por eso el guardián por suite.)

Imprime "V1 OK" SOLO si todo pasa. Exit code 0 = V1 OK, 1 = algún FAIL.
Uso:  python tests/verificar_v1.py [--repo RUTA]
"""
import argparse
import importlib.util
import subprocess
import sys
import time
from pathlib import Path

TIMEOUT_S = 240
APPS = ["archivos", "ajustes", "fotos", "reloj", "calculadora", "notas"]
SUITES = ["compat/ios/tests", "build/tools/tests"]


def check_iso(repo: Path) -> bool:
    iso = repo / "build" / "genesis.iso"
    ok = iso.is_file() and iso.stat().st_size > 300 * 1024 * 1024
    size = iso.stat().st_size if iso.is_file() else 0
    print("[%s] ISO %s (%d bytes, >300MB: %s)"
          % ("PASS" if ok else "FAIL", iso, size, size > 300 * 1024 * 1024))
    return ok


def check_desktops(repo: Path) -> bool:
    roots = [repo / "build" / "config" / "includes.chroot",
             repo / "config" / "includes.chroot"]
    all_ok = True
    for app in APPS:
        name = "sofia-%s.desktop" % app
        found = [r for r in roots
                 if (r / "usr/share/applications" / name).is_file()]
        ok = bool(found)
        all_ok = all_ok and ok
        where = str(found[0] / "usr/share/applications" / name) if ok else "NOT FOUND"
        print("[%s] desktop %s -> %s" % ("PASS" if ok else "FAIL", name, where))
    return all_ok


def check_guia(repo: Path) -> bool:
    guia = repo / "docs" / "guia-usuario.md"
    ok = guia.is_file() and guia.stat().st_size > 0
    print("[%s] guia %s (%d bytes)"
          % ("PASS" if ok else "FAIL", guia,
             guia.stat().st_size if guia.is_file() else 0))
    return ok


def run_suite(repo: Path, rel: str, mode: str) -> bool:
    suite = repo / rel
    if not suite.is_dir():
        print("[FAIL] suite %s: directorio ausente" % suite)
        return False
    # Solo avisar (no fallar) si falta un archivo de test esperado en tools.
    if rel == "build/tools/tests":
        for name in ("test_generate_apps_model.py", "test_sofia.py"):
            if not (suite / name).is_file():
                print("  [AVISO] suite tools: falta %s (si está ausente en el árbol, no falla por sí solo)" % name)
    if mode == "pytest":
        cmd = [sys.executable, "-m", "pytest", "-q", str(suite)]
    else:
        cmd = [sys.executable, "-m", "unittest", "discover",
               "-s", str(suite), "-p", "test_*.py", "-v"]
    print("--- suite %s [mode=%s] timeout=%ds: %s"
          % (rel, mode, TIMEOUT_S, " ".join(cmd)))
    t0 = time.time()
    try:
        proc = subprocess.run(cmd, cwd=str(repo), capture_output=True,
                              text=True, timeout=TIMEOUT_S)
        dt = int(time.time() - t0)
        out = (proc.stdout or "") + (proc.stderr or "")
        tail = "\n".join(out.splitlines()[-25:])
        print("--- suite %s rc=%d en %ds (tail):\n%s" % (rel, proc.returncode, dt, tail))
        ok = proc.returncode == 0
        print("[%s] suite %s" % ("PASS" if ok else "FAIL", rel))
        return ok
    except subprocess.TimeoutExpired as exc:
        dt = int(time.time() - t0)
        partial = ""
        if exc.stdout:
            partial = exc.stdout.decode("utf-8", "replace") if isinstance(exc.stdout, bytes) else str(exc.stdout)
        print("--- suite %s TIMEOUT tras %ds (límite %ds) [FAIL honesto, no se cuelga]\n%s"
              % (rel, dt, TIMEOUT_S, partial[-1500:]))
        print("[FAIL] suite %s (TIMEOUT)" % rel)
        return False


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default="",
                    help="raíz del repo (defecto: padre de tests/)")
    args = ap.parse_args()
    repo = Path(args.repo).resolve() if args.repo else Path(__file__).resolve().parents[1]

    mode = "pytest" if importlib.util.find_spec("pytest") is not None else "unittest"
    print("=== Genesis/SofIA v1 — verificar_v1 ===")
    print("repo: %s" % repo)
    print("python: %s | test mode: %s | per-suite timeout: %ds"
          % (sys.executable, mode, TIMEOUT_S))

    results = []
    results.append(("ISO>300MB", check_iso(repo)))
    results.append(("six .desktop", check_desktops(repo)))
    results.append(("guia-usuario.md", check_guia(repo)))
    for rel in SUITES:
        results.append(("suite " + rel, run_suite(repo, rel, mode)))

    print("=== resumen ===")
    for name, ok in results:
        print("[%s] %s" % ("PASS" if ok else "FAIL", name))
    if all(ok for _, ok in results):
        print("V1 OK")
        return 0
    print("V1 FAIL")
    return 1


if __name__ == "__main__":
    sys.exit(main())
