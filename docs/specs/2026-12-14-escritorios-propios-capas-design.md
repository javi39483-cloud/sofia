# Diseño: escritorios propios del sistema como capas absolutas

Fecha: 2026-12-14. Estado: aprobado por el usuario (conversación de diseño, mismo día).
Relacionado: `docs/2026-12-08-genesis-design.md` (spec v1), intento 12 en `build/SESSION.md`
(phone-frame + placement in-mode + toast), intento 13 (bundles Android, fuera de alcance acá).

## 1. Decisión del usuario (correcciones que definen el modelo)

- **No son escritorios virtuales adentro de una pantalla.** Son los **escritorios
  propios del sistema**: cada uno es una capa principal completa, como la capa de
  personalización de Samsung/Apple sobre Android: se ve solo la capa elegida y
  **en ningún momento aparece la capa original (Plasma) que no fue solicitada**.
- El usuario **elige con cuál trabajar al iniciar** (primera vez / instalación,
  pantalla de bienvenida) y puede **cambiarlo con el botón «Cambiar vista»**
  (y el atajo Ctrl+Alt+V ya existente).
- El elegido es el **absoluto**: es la pantalla del sistema hasta que el usuario
  pide otra. Al reiniciar, aterriza en el último elegido.
- El programa corre **adentro** de la capa elegida (placement in-mode del
  intento 12), nunca como ventana suelta del escritorio clásico.
- Son **3 escritorios propios, como hoy**: Pantalla TV, Pantalla Hogar
  (fusión Android+iOS) y Escritorio clásico. No se separan Android e iOS.

## 2. Enfoque elegido

**A — reforzar la arquitectura actual** (capas SofIA fullscreen sobre Plasma,
con reglas estrictas de visibilidad). Descartados:

- B) Cada capa como sesión separada: lento y las apps abiertas no sobrevivirían
  al cambio (rompe «el programa corre adentro» y sobrevive alojado).
- C) Eliminar Plasma por completo: rehacer el escritorio clásico desde cero;
  trabajo grande sin necesidad para cumplir la regla de visibilidad.

## 3. Reglas de visibilidad absoluta (requisitos)

R1. **Arranque directo.** Al iniciar la sesión, la pantalla va directo a la capa
    persistida (o a la elección de bienvenida en primera vez). Nunca se muestra
    el escritorio Plasma pelado como paso intermedio visible al usuario.
R2. **Nada de la capa no pedida.** En TV y Hogar no se ve ninguna parte de Plasma:
    ni iconos, ni la tira del panel bajo la barra SofIA (deuda visual registrada
    en intentos previos, hoy visible en capturas del intento 12).
R3. **Cambio sin flash.** Al cambiar de vista (botón/atajo) la transición nunca
    expone Plasma. Evidencia del intento 12: tras matar y relanzar la Shell en
    TV, la ventana quedó con `_NET_WM_STATE_BELOW` y la captura mostró el
    escritorio Plasma pelado — ese estado está prohibido en cualquier ruta
    (arranque, relanzamiento, cambio de vista, cierre de la Shell).
R4. **Clásico solo si se elige.** El Escritorio clásico (Plasma) solo aparece
    cuando es la capa persistida/elegida. Salir de TV/Hogar nunca «cae» a Plasma
    por accidente (p. ej. al cerrar la Shell).
R5. **Programas adentro y vivos.** Toda app lanzada corre dentro de la capa
    elegida (in-mode; Waydroid en phone-frame adentro del rect de contenido).
    Al cambiar de vista, las apps sobreviven alojadas (chips en TV/Hogar,
    taskmanager en Clásico, lista Ejecución en todos) y se restauran en su capa.
R6. **Persistencia de la elección.** La elección se guarda en
    `~/.config/sofia/shell.json` (`homeMode`) solo por acciones explícitas del
    usuario (bienvenida, selector, botón Cambiar vista, atajo). Ninguna ruta de
    launch/cierre/fullscreen la muta (ya auditado en el intento 10/11; se
    mantiene como invariante y se re-verifica).

## 4. Componentes afectados (implementación posterior)

- Shell SofIA (`main.qml`/`main.cpp`): `applyHomeModeUI`/arranque — garantizar
  ventana visible y **arriba** (nunca BELOW) al entrar a TV/Hogar; cubrir el
  área del panel Plasma en esos modos (geometría de la ventana/barra o
  ocultar el panel según modo, a definir en el plan con evidencia).
- `sofia-tv-home` (autostart): aterrizar directo en la capa persistida sin
  ventana interina visible; ruta de relanzamiento sin estado BELOW.
- Bienvenida (`welcome applyWelcomePrefs`): la elección inicial de instalación
  es la capa absoluta hasta nuevo cambio.
- Botón «Cambiar vista» + `sofia-view-cycle` + listener Ctrl+Alt+V: sin cambios
  de semántica; se verifica que aplicar el cambio nunca expone Plasma (R3).
- Clásico: sin cambios salvo R4 (solo visible si es la capa elegida).

## 5. Casos borde a cubrir

- Primera vez sin `shell.json`: bienvenida elige; nada de Plasma antes de elegir
  más allá de lo inevitable del login/splash (documentar si queda flash).
- Shell cerrada manualmente en Clásico y atajo desde el escritorio: relanza
  directo en la capa del ciclo, sin paso visible por otra.
- App con fullscreen/splash propio o cliente Wayland puro en TV/Hogar:
  placement in-mode best-effort ya documentado por-app (intento 12); no debe
  romper R2/R3 (si una app no puede alojarse in-mode, se documenta con
  captura, nunca se muestra Plasma para «salir del paso»).
- Reboot tras elegir cada capa: aterriza en esa capa (incl. Clásico sin
  ventana SofIA).

## 6. Verificación (boot-verify, capturas como evidencia)

Para cada capa (TV, Hogar, Clásico): arranque en frío y reboot mostrando solo
esa capa (sin panel Plasma asomando en TV/Hogar). Ciclo completo
TV→Hogar→Clásico→TV con una nota abierta y marker, restaurando por
chip/panel/Ejecución según superficie, con pref solo mutado por los ciclos.
Relanzamiento con Shell cerrada. Spot de phone-frame Waydroid adentro de TV y
Clásico. Todo con `wmctrl -lG`/`xprop` de apoyo (sin BELOW, sin ventanas
Plasma visibles) además de las capturas.

## 7. Fuera de alcance

Escritorios virtuales dentro de una capa; separar Android e iOS en dos capas;
eliminar Plasma (enfoque C); bundles Android del intento 13; Waydroid/Wine
fase 2 (ya en spec v1).
