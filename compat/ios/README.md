# Genesis · Puente de compatibilidad iOS

## Qué es este archivo

`ios_compat.py` es la **primera pieza** de la capa de compatibilidad iOS de Genesis (ver `docs/specs/2026-12-08-genesis-design.md`, sección 4.1). Analiza un paquete iOS local (`.ipa` o carpeta `.app`) **sin ejecutarlo** y genera un informe honesto: qué app es, qué binario trae, por qué no puede correr en Genesis/Linux y qué alternativa sí funciona.

## Qué NO hace (y por qué)

- **No emula iOS ni ejecuta apps `.ipa`.** Una app iOS es un binario Mach-O firmado por Apple que usa frameworks propietarios (UIKit, Foundation…). No existe un emulador legítimo que la corra en Linux, y hacerlo exigiría romper firmas/cifrado (FairPlay), lo cual Genesis no hace.
- No descarga nada, no toca la red y no modifica el paquete analizado.

## Uso

```bash
python ios_compat.py analyze MiApp.ipa
python ios_compat.py analyze MiApp.ipa --out informe.json
python ios_compat.py analyze MiApp.ipa --json   # solo JSON
python ios_compat.py analyze Carpeta.app        # también acepta .app
```

El informe incluye: nombre y Bundle ID, ejecutable y formato del binario
(magic Mach-O/universal/ELF), versión mínima de iOS, plataformas,
frameworks embebidos, extensiones (appex), veredicto, motivos de
incompatibilidad y alternativas viables en Genesis.

## Qué sí se puede hacer con una app iOS en Genesis

1. **Web / PWA:** si el servicio tiene versión web, instalarla como app web de Genesis.
2. **Android:** si existe APK oficial equivalente, usarla en el Espacio Android (Waydroid, Fase 2).
3. **Linux:** si existe paquete `.deb`/Flatpak equivalente.
4. **Reimplementación:** recrear la interfaz y los datos con permiso del titular, sin ejecutar código de Apple.

## Generador de apps web Genesis (`pwa_gen.py`, Task 10)

Si la app iOS tiene versión web, Genesis la instala como app web con
icono propio (esto reemplaza a la `.ipa`, que nunca se ejecuta):

```bash
python3 pwa_gen.py "YouTube" https://www.youtube.com
python3 pwa_gen.py "Mi Banco" https://example.com --out-dir ~/.local/share/applications
```

- Crea `genesis-<slug>.desktop` en `~/.local/share/applications`:
  `Exec=firefox-esr <URL entrecomillada con shlex.quote>`, sin flags
  de perfil (perfil por defecto, instancia única), categoría
  `Network;WebBrowser;`. Colisiones de slug ⇒ sufijo `-2`, `-3`…
  (nunca sobrescribe en silencio).
- Icono: arte propio con PIL (gradiente + inicial, sin logos de
  terceros) en `icons/` junto al lanzador; sin PIL usa el icono del
  tema `web-browser`.
- URL: solo `http`/`https` con host; rechaza `file://`, espacios,
  comillas, backticks, `< > %` y controles. Los metacaracteres de
  shell legítimos (`$ ; & | ( )`…) quedan neutralizados por el
  quoting (round-trip argv exacto, ver tests).
- En la imagen vive en `/usr/share/sofia/tools/pwa_gen.py`, junto al
  inspector (`ios_compat.py`); la copia canónica del repo es esta
  carpeta `compat/ios/` (deben ser idénticas).

Composición inspector → PWA (sin tocar la API del inspector):

```bash
python3 ios_compat.py analyze MiApp.ipa        # veredicto: no ejecutable + alternativas
python3 pwa_gen.py "MiApp" https://servicio.example.com   # la alternativa web, como app
```

Tests: `python -m pytest tests/test_pwa_gen.py tests/test_ios_compat.py -v`

## Piezas siguientes de esta capa (roadmap)

- (Hecho en Task 10) Generador de apps web Genesis (`pwa_gen.py`, arriba).
- Asistente “buscar alternativa”: compara el Bundle ID con el APK/paquete Linux equivalente declarado por el usuario.
- Importador de datos exportados por el usuario desde iOS (archivos/fotos), sin tocar la app firmada.

## Prueba rápida (paquete falso, sin una app real)

```bash
python ios_compat.py analyze Demo.ipa
# Debe responder: binario Mach-O, veredicto "No ejecutable en Genesis"
# y listar las 4 alternativas. Nunca debe decir que la app corre.
```
