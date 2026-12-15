# Escritorios propios como capas absolutas — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Que TV, Hogar y Clásico se comporten como capas absolutas tipo OEM: al iniciar y al cambiar de vista solo se ve la capa elegida, Plasma nunca aparece directo si no fue elegido, y los programas corren adentro de la capa (spec `docs/specs/2026-12-14-escritorios-propios-capas-design.md`, reglas R1–R6).

**Architecture:** Enfoque A de la spec — misma base actual (ventana SofIA frameless a pantalla completa en capa normal + barra separada Above sobre Plasma/KWin), reforzada con tres arreglos puntuales: (1) aterrizaje sin espera ciega en `sofia-tv-home`, (2) barra inferior que cubre físicamente el panel Plasma en TV/Hogar, (3) invariante anti-BELOW al entrar a una capa. Sin cambios de semántica en ciclo/persistencia (ya auditados en intentos 10/11).

**Tech Stack:** Qt5/QML + C++ (bridge `main.cpp`), shell scripts (`sofia-tv-home`, `sofia-view-cycle`), KWin/Plasma 5 (bookworm), wmctrl/xprop, harness QEMU existente (`build/combined-harness.py` + `combined-boot.sh`), live-build para la ISO.

**Precondiciones (no saltear):**
- Cerrar y commitear el árbol actual primero (intento 12 verificado + bundles del intento 13 ya escritos en árbol). Este plan NO reimplementa bundles: el build del intento 13 los incluye tal cual están en el árbol.
- No correr dos sesiones a la vez sobre `E:\genesis` (hubo una sesión paralela el 2026-12-14 que chocó en la publicación).

**Cobertura spec→tareas:** R1 arranque directo → Tasks 2, 5 · R2 nada de Plasma en TV/Hogar → Task 3 · R3 cambio sin flash / nunca BELOW → Tasks 1, 4 · R4 Clásico solo si se elige → Task 6 (verifica) · R5 programas adentro y vivos → Task 6 · R6 persistencia solo explícita → Task 6 (re-verifica).

**Estructura de archivos:**
- Modificar: `build/config/includes.chroot/usr/local/bin/sofia-tv-home` (poll de readiness, sin `sleep 4`).
- Modificar: `build/config/includes.chroot/usr/share/sofia/shell/main.qml` (barra cubre el panel; bienvenida a pantalla completa; llamada anti-BELOW en `enterHomeFullscreen`).
- Modificar: `build/config/includes.chroot/usr/share/sofia/shell/main.cpp` (invokables `clearWindowBelow(id)` y `raiseShellWindow()` con el patrón `runCapture`/`validWinId` existente).
- Crear (solo evidencia, scripts en temp como en sesiones previas): lotes `build/combined-inject.txt` + capturas `build/combined12-capas-*.png`; scripts de lanzamiento en `%TEMP%\opencode\genesis-combined\` numerados con el siguiente libre.
- Modificar al cerrar: `build/SESSION.md`, `docs/guia-usuario.md`.

---

### Task 1: Línea base reproducible (diagnóstico antes de tocar código)

**Files:**
- Crear (temp): scripts de lote `batch-capas1.txt`… en `%TEMP%\opencode\genesis-combined\`
- Evidencia: `build/combined12-capas-base-*.png`, `build/combined-phone1-inject-results.txt`

- [ ] **Step 1: Boot con pref `tv` y capturar aterrizaje + geometrías**

Reusar `combined-boot.sh phone1 6144 /root/combined-apk-persist.img 8 0 4711 4712 7200` (o el puerto libre de la sesión). Lote:
```
SHOT combined12-capas-base-boot.png
CMD cat ~/.config/sofia/shell.json; echo CB_PREF; DISPLAY=:0 wmctrl -lG; echo CB_WM1
CMD SID=$(DISPLAY=:0 wmctrl -l | awk '/sofia/{print $1; exit}'); DISPLAY=:0 xprop -id $SID _NET_WM_STATE; echo CB_STATE1
```
Expected: ventana SofIA 1280x800; anotar si estado contiene `BELOW` y si el panel Plasma (y=744,h=56) asoma bajo la barra (captura).

- [ ] **Step 2: Repetir tras relanzamiento `pkill` + `sofia-tv-home`**

```
CMD pkill sofia-shell; sleep 2; DISPLAY=:0 /usr/local/bin/sofia-tv-home; echo rc=$?; sleep 3; DISPLAY=:0 wmctrl -lG; echo CB_RELAUNCH_WM
CMD SID=$(DISPLAY=:0 wmctrl -l | awk '/sofia/{print $1; exit}'); DISPLAY=:0 xprop -id $SID _NET_WM_STATE; echo CB_STATE2
SHOT combined12-capas-base-relaunch.png
```
Expected (bug conocido 2026-12-14): estado con `_NET_WM_STATE_BELOW` y/o captura con Plasma pelado. Si no reproduce, registrarlo y seguir igual con Tasks 3–4 como refuerzo.

- [ ] **Step 3: Anotar la línea base en el borrador de sesión**

Append a `build/SESSION.md` sección "Capas absolutas — línea base (intento 12)": estados xprop, geometría de barra vs panel, timestamps de aterrizaje. Sin commit todavía.

---

### Task 2: `sofia-tv-home` sin espera ciega (R1)

**Files:**
- Modify: `build/config/includes.chroot/usr/local/bin/sofia-tv-home:14` (reemplazar `sleep 4`)

- [ ] **Step 1: Reemplazar el `sleep 4` por poll de readiness**

```sh
# Readiness poll (was: sleep 4): esperar a que KWin responda y haya
# al menos una ventana (panel/desktop), chequeando cada 100 ms,
# máximo ~4 s. Lanzar apenas esté listo: mientras esperamos en
# silencio se ve el escritorio Plasma pelado (flash prohibido, R1).
if [ -n "${DISPLAY:-}" ] && command -v wmctrl >/dev/null 2>&1; then
  i=0
  while [ $i -lt 40 ]; do
    nwin=$(wmctrl -l 2>/dev/null | grep -c . || true)
    [ "${nwin:-0}" -ge 1 ] && break
    sleep 0.1; i=$((i+1))
  done
else
  sleep 4
fi
```

- [ ] **Step 2: Sintaxis y humo en host**

Run: `wsl -d Debian -- sh -n /mnt/e/genesis/build/config/includes.chroot/usr/local/bin/sofia-tv-home`
Expected: sin salida (rc=0).

- [ ] **Step 3: Verificar en el próximo boot (Task 6)**

El aterrizaje TV/Hogar debe ocurrir apenas haya ventana del panel, sin los 4 s de Plasma visible. Anotar tiempos del journal en `SESSION.md`.

---

### Task 3: La barra inferior cubre el panel Plasma en TV/Hogar (R2)

**Files:**
- Modify: `build/config/includes.chroot/usr/share/sofia/shell/main.qml:774-784` (`homeGeomTimer`)
- Modify: `build/config/includes.chroot/usr/share/sofia/shell/main.qml:286-295` (`prefPollTimer`, enforcement continuo)

Contexto verificado: el panel Plasma ocupa y=744,h=56 (bottom=800); la barra Above mide 48 y KWin la clampea al workarea al mapear (por eso asoma la tira). La barra debe cubrir el rect exacto del panel: y=Screen.height-56, h=56.

- [ ] **Step 1: `homeGeomTimer` aplica el rect del panel (antes: `- 48`, h=48)**

```qml
    Timer {
        id: homeGeomTimer
        interval: 200; repeat: false
        onTriggered: {
            if (root.tvMode) {
                root.setGeometry(0, 0, Screen.width, Screen.height);
                root.raise();
                // Cover the Plasma panel rect exactly (y=744,h=56 at
                // 800p): the Above bar hides the unrequested layer.
                bottomBar.setGeometry(0, Screen.height - 56, Screen.width, 56);
                bottomBar.raise();
            }
        }
    }
```

- [ ] **Step 2: Enforcement en `prefPollTimer` (si KWin vuelve a clamplear, se re-aplica)**

Insertar al inicio del `onTriggered` existente (después del guard `bridge`), antes del bloque del pref:

```qml
            // R2: keep the bar over the Plasma panel rect while a
            // fullscreen layer is showing (KWin clamps on map).
            if (root.tvMode && bottomBar.visible) {
                bottomBar.setGeometry(0, Screen.height - 56, Screen.width, 56);
                bottomBar.raise();
            }
```

- [ ] **Step 3: Verificar en boot (Task 6)**

`wmctrl -lG` de la barra: y=744, h=56 (bottom=800). Captura TV/Hogar sin iconos ni reloj de Plasma asomando bajo la barra.

---

### Task 4: Invariante anti-BELOW al entrar a una capa (R3)

**Files:**
- Modify: `build/config/includes.chroot/usr/share/sofia/shell/main.cpp:1258` (después de `toggleWindowFullscreen`, antes de `signals:`)
- Modify: `build/config/includes.chroot/usr/share/sofia/shell/main.qml:759-765` (`enterHomeFullscreen`) y `:777-783` (`homeGeomTimer`)

Patrón a copiar (existente, `main.cpp:1244-1258`): `QStandardPaths::findExecutable("wmctrl")` + `validWinId(id)` + `runCapture(wmctrl, {...}, rc, 3000)`. `root.lower()` en `fsBehindApp()` (main.qml:808-818) NO se toca: bajar detrás de una app lanzada es transitorio y legítimo; lo prohibido es que la Shell quede BELOW sin app al frente.

- [ ] **Step 1: Agregar invokables al bridge C++**

```cpp
    // Capas absolutas (spec 2026-12-14, R3): la ventana SofIA nunca
    // queda en _NET_WM_STATE_BELOW al entrar a una capa (reproducido
    // en intento 12 tras pkill+sofia-tv-home: Plasma pelado visible
    // con la Shell escondida debajo).
    Q_INVOKABLE bool clearWindowBelow(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-r"), id,
                            QStringLiteral("-b"), QStringLiteral("remove,below")},
                   rc, 3000);
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-a"), id}, rc, 3000);
        return rc == 0;
    }

    Q_INVOKABLE bool raiseShellWindow() const {
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        const QString out = runCapture(wmctrl, {QStringLiteral("-l"), QStringLiteral("-G")}, rc, 3000);
        if (rc != 0) return false;
        // Root shell = ventana cliente "sofia" de mayor área (la
        // barra inferior es el otro cliente sofia y es baja).
        QString best; long bestArea = -1;
        const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QStringList tok = line.trimmed().split(QChar(' '), Qt::SkipEmptyParts);
            if (tok.size() < 7 || tok.at(6) != QStringLiteral("sofia")) continue;
            const long area = long(tok.at(4).toInt()) * long(tok.at(5).toInt());
            if (area > bestArea) { bestArea = area; best = tok.at(0); }
        }
        if (best.isEmpty()) return false;
        return clearWindowBelow(best);
    }
```

- [ ] **Step 2: Llamar desde QML al entrar a la capa**

En `enterHomeFullscreen()` después de `root.raise();` (main.qml:765):

```qml
        if (typeof bridge !== "undefined" && bridge
                && typeof bridge.raiseShellWindow === "function")
            bridge.raiseShellWindow();
```

Y las mismas 3 líneas en `homeGeomTimer.onTriggered` después de `bottomBar.raise();`.

- [ ] **Step 3: Gate de sintaxis**

Si existen en temp los scripts de la sesión del intento 12 (`34-brace-check.py`, `35-qmllint.sh` en `%TEMP%\opencode\genesis-combined\`), correrlos contra el árbol. El gate duro es el hook `0997-sofia-shell.hook.chroot` durante el build (Task 7): si falla, no avanzar.

---

### Task 5: Primera vez — la bienvenida también cubre la pantalla (R1)

**Files:**
- Modify: `build/config/includes.chroot/usr/share/sofia/shell/main.qml:2338` (rama undecided en `Component.onCompleted`, donde `welcomeVisible = true`)

Hoy, sin pref, `sofia-tv-home` lanza la Shell **en ventana**: se ven los bordes y el escritorio Plasma detrás antes de elegir. Precedente en el mismo archivo (main.qml:3763): `root.tvMode = true; root.enterHomeFullscreen();`.

- [ ] **Step 1: Confirmar el binding de visibilidad de la barra**

Leer `main.qml:878-930`: verificar que `bottomBar.visible` depende de `tvMode` (si depende de otra condición, anotarla — la barra puede aparecer bajo la bienvenida; en ese caso el Step 2 no cambia).

- [ ] **Step 2: Pantalla completa desde el primer frame en undecided**

Después de `welcomeVisible = true;` (línea 2338), agregar:

```qml
            // Primera vez (R1): la bienvenida cubre toda la pantalla;
            // Plasma no se ve detrás de la ventana antes de elegir.
            root.tvMode = true;
            root.enterHomeFullscreen();
```

`applyWelcomePrefs` (main.qml:458) ya aplica el modo elegido después; no tocar esa ruta.

- [ ] **Step 3: Verificar en boot fresco (Task 6)**

Persistencia con `homeMode` borrado: la bienvenida se ve a pantalla completa, sin escritorio Plasma alrededor.

---

### Task 6: Verificación por boots (evidencia por regla)

**Files:**
- Crear (temp): lanzadores/lotes numerados siguientes en `%TEMP%\opencode\genesis-combined\`
- Evidencia: `build/combined12-capas-*.png`, resultados `build/combined-<mode>-inject-results.txt`
- Modificar al cerrar: `build/SESSION.md` (tabla regla→evidencia)

Reglas de relay (harness probado): cada lote **reemplaza** `build/combined-inject.txt` (nunca append); CMD con `DISPLAY=:0`; `sync` + `EXITBOOT` al final de cada boot, siempre. Resolución 1280×800.

- [ ] **Step 1: Boot A — aterrizaje TV sin Plasma (R1, R2, R3)**

Lanzar `combined-boot.sh capas1 6144 /root/combined-apk-persist.img 8 0 4711 4712 7200`. Lote:
```
CMD python3 -c "import json,os; p=os.path.expanduser('~/.config/sofia/shell.json'); d=json.load(open(p)); d['homeMode']='tv'; d['tvHome']=True; json.dump(d,open(p,'w'))"; sync; echo CB_PREF_TV
CMD pkill sofia-shell; sleep 2; DISPLAY=:0 /usr/local/bin/sofia-tv-home; echo rc=$?; sleep 3; DISPLAY=:0 wmctrl -lG; echo CB_LANDING
CMD SID=$(DISPLAY=:0 wmctrl -l | awk '/sofia/{print $1; exit}'); DISPLAY=:0 xprop -id $SID _NET_WM_STATE; echo CB_STATE
SHOT combined12-capas-tv-landing.png
```
Expected: captura solo TV (sin tira Plasma); `wmctrl -lG` barra y=744 h=56; xprop sin `BELOW`.

- [ ] **Step 2: Ciclo con Notas abierta y marker (R3, R5, R6)**

Abrir Notas con la secuencia probada en vcboot1 (`KEY alt-2`, `XCLICK 640 42 1`, `KEY ctrl-a`, `TYPE notas`, `KEY down`, `KEY ret`, `WAIT 7`), click al cuerpo + `TYPE capas-marker`. Después, por cada paso: `KEY ctrl-alt-v` + `WAIT 1` + `SHOT` inmediato (toast) + `WAIT 4` + `SHOT` + `CMD cat ~/.config/sofia/shell.json; DISPLAY=:0 wmctrl -lG`:
1. tv→fusion: Hogar sin strip; restaurar Notas (chip o Ejecución).
2. fusion→classic: Notas ventana decorada sobre Plasma; pref `classic`.
3. classic→tv: chip restaura Notas con marker; xprop sin BELOW.
Cerrar el boot en `classic` con `CMD sync; echo CB_SYNC` + `EXITBOOT`. Pref debe cambiar **solo** en los ciclos.

- [ ] **Step 3: Boot B — reboot aterriza en Clásico y relanza TV (R1, R4)**

Misma persistencia, `FRESH=0`, modo `capas2`. Lote 1: `SHOT` + pref/wmctrl (esperado: Plasma solo, sin ventana SofIA). Lote 2 (Shell cerrada): `KEY ctrl-alt-v`, `WAIT 8`, `SHOT`, `CMD cat shell.json; pgrep -a -f 'sofia-shell --tv-home'` (patrón probado vcboot1). Terminar con sync + EXITBOOT.

- [ ] **Step 4: Spot primera vez (R1)**

En el mismo boot B o uno nuevo: backup del pref en el guest (`cp ~/.config/sofia/shell.json /tmp/pref.bak`), borrar `homeMode`/`tvHome` del JSON, `pkill sofia-shell` + `sofia-tv-home`, `SHOT` de la bienvenida (esperado: pantalla completa, sin Plasma alrededor). Elegir Hogar con clicks derivados de **esa** captura (no coordenadas adivinadas); verificar pref `fusion`. Restaurar backup si la sesión sigue.

- [ ] **Step 5: Tabla en `SESSION.md`**

Una fila por regla R1–R6 → captura + línea de evidencia (xprop/wmctrl/pref). Lo no probado se escribe como pendiente (sin sobreventa, como siempre).

---

### Task 7: Build intento 13, postcheck, docs y commit

**Files:**
- Crear (temp): wrapper de build numerado siguiente (patrón `genesis-combined\15-build2.sh`, log `build/build-combined13.log`) y postcheck adaptado de `38-postcheck12.sh` (con guard `mountpoint -q`)
- Modificar: `build/SESSION.md`, `docs/guia-usuario.md`, `README.md` (estado v1: sha/tamaño de la nueva ISO)

- [ ] **Step 1: Limpiar workdir viejo y lanzar el build**

En WSL root: `rm -rf /root/genesis-build.J9oyVs` (workdir del intento 12, ya publicado y verificado sha `69758d10…`). Lanzar wrapper desacoplado: `GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh 2>&1 | tee build-combined13.log`. Esperar con script de espera por PID (patrón `wait12.sh`): el build tarda ~20–25 min.

- [ ] **Step 2: Publicar la ISO (procedimiento intento 12)**

Si el `cp` final falla con ENOMEM o phantom: (a) desmontar hasta dejar **1** montaje de `/mnt/e` (`while [ $(mount|grep -c " on /mnt/e type 9p ") -gt 1 ]; do umount -l /mnt/e; done`), (b) copiar desde `/root/genesis-build.*/genesis.iso` con retry ×3 verificando sha origen=destino en la misma sesión, (c) si el rename drvfs falla, `cmd /c move /Y "E:\genesis\build\.genesis.iso.new" "E:\genesis\build\genesis.iso"` desde Windows. Verificar `Get-FileHash` en Windows = sha del workdir. Recién ahí borrar el workdir ext4.

- [ ] **Step 3: Postcheck árbol↔ISO**

Adaptar `38-postcheck12.sh`: hashes tree=iso en **todos** los archivos comparados (incluidos los de bundles, que esta vez sí van buildeados), grep de wiring nuevo en la ISO:
```
grep -n "raiseShellWindow\|clearWindowBelow" <iso>/main.cpp
grep -n "Screen.height - 56" <iso>/main.qml
grep -n "Readiness poll" <iso>/sofia-tv-home
```
Expected: todo YES y `ldd` sin `not found` en `sofia-shell`/`sofia-view-listener`.

- [ ] **Step 4: Verificación de host**

Run: `python tests\verificar_v1.py` (en `E:\genesis`)
Expected: `V1 OK` (22 + 12 tests).

- [ ] **Step 5: Docs**

`SESSION.md`: entrada intento 13 (capas absolutas) con la tabla R1–R6 y sha de la ISO. `guia-usuario.md`: sección corta — al iniciar elegís tu escritorio (TV/Hogar/Clásico), «Cambiar vista» lo cambia, y nunca se ve otro escritorio que no hayas pedido. `README.md` §Estado v1: actualizar sha/tamaño; el tag `genesis-v1.0.0` sigue pendiente de hardware real (no tocar).

- [ ] **Step 6: Commit (solo archivos del plan)**

```bash
git add build/config/includes.chroot/usr/local/bin/sofia-tv-home \
        build/config/includes.chroot/usr/share/sofia/shell/main.qml \
        build/config/includes.chroot/usr/share/sofia/shell/main.cpp \
        build/SESSION.md docs/guia-usuario.md README.md \
        docs/specs/2026-12-14-escritorios-propios-capas-design.md \
        docs/plans/2026-12-14-escritorios-propios-capas.md
git commit -m "feat: capas absolutas — TV/Hogar/Clásico sin Plasma visible no solicitado"
git push
```
Expected: commit creado y pusheado; el working tree queda solo con artefactos untracked de `build/` (capturas/scripts de harness, como hasta ahora).

---

**Self-review (hecha al escribir):** R1→T2/T5/T6, R2→T3/T6, R3→T1/T4/T6, R4→T6, R5→T6, R6→T6; sin placeholders (los únicos condicionales son gates con comando y fallback explícitos); nombres consistentes (`raiseShellWindow`, `clearWindowBelow`, `homeGeomTimer`, `prefPollTimer`) en todas las tareas.




