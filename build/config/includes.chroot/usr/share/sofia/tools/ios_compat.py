#!/usr/bin/env python3
"""
Genesis · Capa puente de compatibilidad iOS (inspector de .ipa)

QUÉ HACE
--------
Analiza una app iOS empaquetada (.ipa o carpeta .app) SIN ejecutarla y
produce un informe de compatibilidad para Genesis:

- Bundle ID, nombre, ejecutable y versión mínima de iOS (Info.plist)
- Arquitectura del binario (magic Mach-O / universal / ELF)
- Frameworks embebidos y extensiones (appex) si están en el paquete
- Veredicto honesto y alternativas viables en Genesis:
  versión web/PWA, versión Android (Waydroid) o Linux nativa,
  o reimplementación de la interfaz con datos del usuario.

LO QUE NO HACE (a propósito)
----------------------------
- No ejecuta código iOS: una .ipa es Mach-O firmado por Apple y usa
  frameworks propietarios (UIKit/Foundation...). No existe emulador
  legítimo que la corra en Linux/Genesis, y Genesis no rompe firmas,
  cifrado ni DRM de terceros.
- No descarga nada ni toca la red. Solo lee el paquete local.

Uso:
    python ios_compat.py analyze MiApp.ipa
    python ios_compat.py analyze MiApp.ipa --out informe.json
    python ios_compat.py analyze MiApp.ipa --json
"""

from __future__ import annotations

import argparse
import json
import plistlib
import sys
import zipfile
from pathlib import Path


MAGICS = {
    b"\xfe\xed\xfa\xce": "Mach-O 32-bit (cabecera big-endian)",
    b"\xce\xfa\xed\xfe": "Mach-O 32-bit (cabecera little-endian)",
    b"\xfe\xed\xfa\xcf": "Mach-O 64-bit (cabecera big-endian)",
    b"\xcf\xfa\xed\xfe": "Mach-O 64-bit (cabecera little-endian)",
    b"\xca\xfe\xba\xbe": "Universal / Fat (varias arquitecturas Mach-O)",
    b"\x7fELF": "ELF (formato Linux/Android, no iOS)",
}


class ZipSource:
    """Lee un .ipa (zip) normalizando rutas sin el prefijo Payload/."""

    def __init__(self, path: Path):
        self._zf = zipfile.ZipFile(path)
        self._map = {}
        for name in self._zf.namelist():
            if name.startswith("Payload/"):
                self._map[name[len("Payload/"):]] = name

    def names(self) -> list[str]:
        return list(self._map)

    def head(self, norm_name: str, n: int) -> bytes:
        with self._zf.open(self._map[norm_name]) as fh:
            return fh.read(n)

    def close(self) -> None:
        self._zf.close()


class DirSource:
    """Lee una carpeta .app (o una carpeta que contiene Payload/)."""

    def __init__(self, path: Path):
        base = path.parent if (path / "Info.plist").exists() else path
        self._map = {}
        for file in base.rglob("*"):
            if file.is_file():
                rel = file.relative_to(base).as_posix()
                if rel.startswith("Payload/"):
                    rel = rel[len("Payload/"):]
                self._map[rel] = file

    def names(self) -> list[str]:
        return list(self._map)

    def head(self, norm_name: str, n: int) -> bytes:
        with open(self._map[norm_name], "rb") as fh:
            return fh.read(n)

    def close(self) -> None:
        pass


def load_source(path: Path):
    if path.is_file() and zipfile.is_zipfile(path):
        return ZipSource(path)
    if path.is_dir():
        return DirSource(path)
    raise SystemExit(f"No se reconoce el paquete iOS: {path} (se esperaba .ipa o carpeta .app)")


def find_app_prefix(names: list[str]) -> str:
    for name in names:
        parts = name.split("/", 1)
        if len(parts) == 2 and parts[0].endswith(".app"):
            return parts[0] + "/"
    raise SystemExit("El paquete no contiene ninguna carpeta .app válida")


def analyze(path: Path) -> dict:
    src = load_source(path)
    try:
        names = src.names()
        prefix = find_app_prefix(names)
        app_stem = prefix[:-1].rsplit("/", 1)[-1][:-4]  # sin ".app"

        info: dict = {}
        info_name = prefix + "Info.plist"
        if info_name in names:
            try:
                raw = src.head(info_name, 1048576)
                if len(raw) >= 1048576:
                    info = {"_error_lectura_info_plist": "Info.plist demasiado grande (>1 MiB), lectura omitida"}
                else:
                    info = plistlib.loads(raw)
                    if not isinstance(info, dict):
                        info = {}
                    else:
                        for _key in ("CFBundleExecutable", "CFBundleDisplayName",
                                     "CFBundleName", "CFBundleIdentifier",
                                     "MinimumOSVersion"):
                            if _key in info and not isinstance(info[_key], str):
                                info[_key] = None
                        if "CFBundleSupportedPlatforms" in info:
                            _platforms = info["CFBundleSupportedPlatforms"]
                            info["CFBundleSupportedPlatforms"] = (
                                [item for item in _platforms if isinstance(item, str)]
                                if isinstance(_platforms, list) else None
                            )
                        if "UIDeviceFamily" in info:
                            _family = info["UIDeviceFamily"]
                            info["UIDeviceFamily"] = (
                                _family
                                if isinstance(_family, list)
                                and all(isinstance(item, int) and not isinstance(item, bool)
                                        for item in _family)
                                else None
                            )
            except Exception as exc:  # plist corrupto: seguimos con el resto
                info = {"_error_lectura_info_plist": str(exc)}

        executable = info.get("CFBundleExecutable") or app_stem
        exe_name = prefix + executable
        magic_hex = None
        magic_desc = None
        if exe_name in names:
            try:
                head = src.head(exe_name, 4)
                magic_hex = head.hex(" ")
                magic_desc = MAGICS.get(head, "Formato desconocido")
            except Exception:
                magic_hex = None
                magic_desc = None

        frameworks = sorted({
            n.split("/")[2]
            for n in names
            if n.startswith(prefix + "Frameworks/") and len(n.split("/")) > 3
        })
        extensions = sorted({
            n.split("/")[2]
            for n in names
            if n.startswith(prefix + "PlugIns/") and len(n.split("/")) > 3
        })

        is_macho = bool(magic_desc and magic_desc.startswith(("Mach-O", "Universal")))
        reasons: list[str] = []
        if is_macho:
            reasons += [
                "El binario es Mach-O de iOS/macOS; Genesis (Linux) ejecuta ELF: los formatos no son compatibles.",
                "La app usa frameworks propietarios de Apple (UIKit/Foundation), no disponibles en Genesis.",
                "La app está firmada para iOS y puede incluir FairPlay/servicios Apple (iCloud, Push); Genesis no puede ejecutarla ni re-firmarla.",
            ]
        elif magic_desc and magic_desc.startswith("ELF"):
            reasons.append("El ejecutable es ELF (Linux/Android), no una app iOS Mach-O: revisa si el paquete es el correcto.")
        else:
            reasons.append("No se pudo identificar el ejecutable como Mach-O iOS.")
        if info.get("MinimumOSVersion"):
            reasons.append(f"Versión mínima de iOS declarada: {info['MinimumOSVersion']} (solo aplica a dispositivos Apple).")

        return {
            "input": str(path),
            "app_name": info.get("CFBundleDisplayName") or info.get("CFBundleName") or app_stem,
            "bundle_id": info.get("CFBundleIdentifier"),
            "executable": executable,
            "minimum_os_version": info.get("MinimumOSVersion"),
            "supported_platforms": info.get("CFBundleSupportedPlatforms"),
            "device_family": info.get("UIDeviceFamily"),
            "binary_magic": magic_hex,
            "binary_format": magic_desc,
            "embedded_frameworks": frameworks,
            "extensions": extensions,
            "ejecutable_en_genesis": False,
            "veredicto": (
                "No ejecutable en Genesis: incompatibilidad de formato/plataforma con iOS. "
                "Usa una alternativa (web/PWA, Android o Linux) o reimplementa la interfaz."
            ),
            "motivos": reasons,
            "alternativas_genesis": [
                "Versión web / PWA: si el servicio tiene sitio web, instálala en Genesis como app web con icono propio.",
                "Versión Android: busca el APK oficial equivalente y úsalo con el Espacio Android (Waydroid, Fase 2).",
                "Versión Linux: busca un paquete .deb o Flatpak equivalente.",
                "Reimplementación: Genesis puede recrear la interfaz y tus datos (con tu permiso), sin ejecutar código de Apple.",
            ],
            "nota": "Este inspector no ejecuta la app ni rompe firmas/cifrado: solo lee metadatos del paquete local.",
        }
    finally:
        src.close()


def print_human(report: dict) -> None:
    print(f"App iOS analizada : {report['app_name']}  ({report.get('bundle_id') or 'sin bundle id'})")
    print(f"Ejecutable        : {report['executable']}  [{report.get('binary_format') or 'sin datos'}]")
    print(f"Mínimo iOS        : {report.get('minimum_os_version') or '-'}   Plataformas: {report.get('supported_platforms') or '-'}")
    if report["embedded_frameworks"]:
        print(f"Frameworks        : {', '.join(report['embedded_frameworks'])}")
    if report["extensions"]:
        print(f"Extensiones       : {', '.join(report['extensions'])}")
    print(f"\nVeredicto         : {report['veredicto']}")
    print("\nMotivos:")
    for reason in report["motivos"]:
        print(f"  - {reason}")
    print("\nQué sí puedes hacer en Genesis:")
    for alt in report["alternativas_genesis"]:
        print(f"  - {alt}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Genesis · Inspector de compatibilidad iOS (.ipa)")
    sub = parser.add_subparsers(dest="command", required=True)
    analyze_cmd = sub.add_parser("analyze", help="Analiza un .ipa o una carpeta .app")
    analyze_cmd.add_argument("path", type=Path, help="Ruta al .ipa o a la carpeta .app")
    analyze_cmd.add_argument("--out", type=Path, help="Guardar el informe JSON en esta ruta")
    analyze_cmd.add_argument("--json", action="store_true", help="Imprimir solo el JSON del informe")
    args = parser.parse_args(argv)

    if args.command == "analyze":
        report = analyze(args.path)
        if args.out:
            args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        if args.json:
            print(json.dumps(report, ensure_ascii=False, indent=2))
        else:
            print_human(report)
            if args.out:
                print(f"\nInforme guardado en: {args.out}")
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main())
