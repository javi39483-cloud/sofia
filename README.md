# Genesis v1

## Qué es Genesis v1

Genesis v1 es un sistema vivo por USB para PC x86_64 (UEFI), con persistencia en el mismo USB y sin modificar Windows. Se construye sobre una base libre (Linux/Debian) con una interfaz unificada inspirada en iOS, Android y Windows.

El diseño aprobado está en `docs/specs/2026-12-08-genesis-design.md`.

## Cómo seguir el plan

El plan de implementación v1 está en:

- `docs/plans/2026-12-08-genesis-v1.md`

Seguir las tareas en orden desde ese plan.

## Cómo probar el inspector iOS

Desde la carpeta `genesis/`:

```bash
python compat/ios/ios_compat.py analyze <app.ipa>
```

Ejemplo: `python compat/ios/ios_compat.py analyze MiApp.ipa`

El inspector analiza el paquete `.ipa` sin ejecutarlo y genera un informe sobre el binario y su compatibilidad con Genesis.

## Estado

- Spec aprobada: `docs/2026-12-08-genesis-design.md` (aprobada por el usuario).
- En construcción.

## Estado v1

ISO actual (`build/genesis.iso`): **1548091392 bytes**, sha256
`c5756911aed6627ca7e02aecfa942d17ee422e0079906749d28ae86919094733`
(capas absolutas TV/Hogar/Clásico + herramientas Echo + Análisis SofIA + fixes Waydroid dentro; verificar en hardware real antes del tag v1.0.0).

**Sin sobreventa:** lo probado en VM/QEMU está marcado como tal. La prueba
en **hardware real es PENDIENTE del usuario** (`docs/checklist-hardware.md`,
todavía sin rellenar) y el tag `genesis-v1.0.0` queda pendiente de esa
prueba (plan Task 11, Step 5).

Criterios de éxito v1 (spec §6, `docs/2026-12-08-genesis-design.md`) mapeados a evidencia:

| Criterio (spec §6) | Evidencia | Estado |
|---|---|---|
| Arranca en esta PC desde USB sin tocar Windows | VM QEMU CD-boot: `build/final-grub.png` + `build/final-splash.png` + `build/final-desktop.png` (pasada final Task 11 en `build/SESSION.md`); arranque USB UEFI real en `docs/checklist-hardware.md` | VM: probado · **PC real: PENDIENTE usuario** |
| Persistencia tras reiniciar desde USB | `build/final-persist-boot2.png` + prueba serial boot1/boot2 en `build/SESSION.md` (Task 11); `build/make-persistence.sh` (`/home union,source=home`) | VM: probado (re-prueba final Task 11) |
| Escritorio usable (dock, Inicio+buscador, widgets, panel rápido) | `build/task8-desktop.png`, captures de Shell en `build/SESSION.md` (Tasks 5–6) | VM: probado |
| Apps básicas: Archivos, Ajustes, Fotos, Reloj, Calculadora, Notas y Firefox | `build/task8-archivos.png`, `build/task8-ajustes.png`, `build/task8-fotos.png`, `build/task8-calc.png` (15), `build/task8-notas.png`, `build/task8-reloj-a.png`; suites en `tests/verificar_v1.py` | VM: probado |
| IA SofIA (panel proponer/aplicar/deshacer, enseñar/imitar, pack) | `build/task12fix-panel.png`, sección Task 12 en `build/SESSION.md`; `build/config/includes.chroot/usr/share/sofia/tools/sofia_ops.py` | VM: motor probado; clics GUI = fila del checklist |
| WiFi, sonido y brillo en hardware real | `docs/checklist-hardware.md` (filas WiFi/sonido/brillo) | **PENDIENTE usuario** |
| Windows arranca intacto tras apagar Genesis | `docs/checklist-hardware.md` (fila “Windows intacto”) | **PENDIENTE usuario** (por diseño live, sin instalación) |
| Verificación automática Task 11 Step 1 | `tests/verificar_v1.py` → `V1 OK` en host Windows (pytest: 22 + 12 tests) | Probado en host |

Limitaciones conocidas (sin maquillar):

- **Waydroid/Wine: fase 2.** No están en v1. Sin Play Integrity.
- **Cuenta del asistente no persiste en live:** solo persiste `/home`;
  los paquetes del sistema tampoco persisten (ver `docs/guia-usuario.md` §3).
- **OpenCode con TU clave:** sin clave usa el modelo gratuito **con red**;
  sin red degrada con mensaje honesto. Requiere CPU con **SSE4.2**.
- Apps de iOS: solo **inspector sin ejecutar + generador PWA web**, nunca
  ejecución nativa.
- Gráficas NVIDIA limitadas (Nouveau); Secure Boot puede requerir
  desactivarse en algunos equipos.
- Deudas visuales/harness registradas en `build/SESSION.md`: título chico
  del widget/menú GRUB con leve superposición; captura única del trío
  Archivos/Ajustes/Fotos en un solo viewport de la grid (probados por
  separado); shortcut “Mi PC” sigue apuntando al original KDE (abre
  Dolphin igual). Clics GUI de la IA/servicemenu sin terminar de probar en
  VM: quedan como filas del checklist de hardware.

Construir la ISO (comando canónico, en WSL Debian como root):

```bash
cd /mnt/e/genesis/build && GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh
```

(ver cabecera de `build/build-iso.sh`: drvfs no puede crear nodos de
dispositivo, por eso el workdir va a ext4.) Verificar tras construir:

```bash
python tests/verificar_v1.py   # debe imprimir: V1 OK
```

Crear el USB para probar: `installer-windows/crear-usb-genesis.ps1`
(Ventoy + confirmación `BORRAR`; ver `docs/guia-usuario.md`).

Comunidad/pack: el diseño de ecosistema (skills/MCPs, pack
exportar/importar) está en `docs/2026-12-08-genesis-design.md` (§2.2) y
`docs/2026-12-11-sofia-ia-presence.md`; la herramienta es
`sofia_pack.py` en la ISO (`/usr/share/sofia/tools/`).
