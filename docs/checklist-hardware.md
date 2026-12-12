# Checklist de hardware — Genesis / SofIA v1 (PC real, desde USB)

Probalo en una PC real arrancando desde el USB creado con
`installer-windows/crear-usb-genesis.ps1` (ver `docs/guia-usuario.md` §1).

## Cómo completar esta tabla

1. Ejecutá las pruebas en orden, **en la PC real** (no solo en QEMU).
2. En **Resultado** escribí solo `PASS`, `FAIL` o `NA` (no aplica).
   La columna viene **vacía a propósito**: la llena el usuario.
3. En **Nota** anotá lo que viste: modelo de PC, qué falló, mensajes,
   renderer gráfico, etc. Si una prueba da `FAIL`, anotá el paso exacto.
4. Devolvé esta tabla completa (tal cual, con PASS/FAIL/NA) a quien te
   entregó la tarea — cualquier `FAIL` **detiene la salida v1** hasta
   corregirlo y repetir esa fila.

| Prueba | Comando en Genesis | Resultado (PASS/FAIL/NA) | Nota |
|---|---|---|---|
| Arranque USB UEFI en PC real | Menú de boot UEFI (F12/F11/F8) → USB → Ventoy → `genesis.iso` |  |  |
| Plymouth splash logo v2 (16:9 sin recorte) | Pantalla de carga al arrancar: logo SofIA centrado, sin cortes |  |  |
| GRUB menú sin tachado | Menú GRUB legible, sin texto tachado/superpuesto (título chico del widget: deuda conocida) |  |  |
| Escritorio Genesis estable | Esperar a escritorio: 4 iconos (SofIA IA / Mi PC / Navegador / Papelera), dock, reloj |  |  |
| Shell: buscar / apps / panel rápido | Abrir Shell, buscar una app, abrirla; abrir panel rápido (WiFi/sonido/brillo) |  |  |
| Asistente primer arranque | Entrada “Instalar”: usuario/clave/idioma/zona; entrar al escritorio con esa cuenta |  |  |
| Persistencia reboot | `echo persistencia-ok > ~/prueba.txt`, reiniciar desde USB, `cat ~/prueba.txt` |  |  |
| WiFi real | Panel rápido → WiFi → conectar a tu red; `nmcli device status` |  |  |
| Audio real (speaker) | Reproducir audio/sonido de prueba por parlantes |  |  |
| Audio real (mic) | Grabar con micrófono (Ajustes → Audio / grabadora) y reproducir |  |  |
| Brillo | Teclas de brillo, o `brightnessctl -m` |  |  |
| Mouse/teclado | Mover, clic, escribir `ñáéí` |  |  |
| Discover instalar app pequeña (Flathub) | Discover → buscar app pequeña de Flathub → instalar → abrirla |  |  |
| Firefox web | Abrir Firefox, cargar una página con red |  |  |
| LibreOffice abrir documento | Abrir un `.odt`/`.docx` de prueba en LibreOffice |  |  |
| IA panel clics GUI — Proponer | Pedido de ejemplo: “pon la carpeta Descargas en verde” → Proponer (ver diff) |  |  |
| IA panel clics GUI — Aplicar | Revisar diff → Aplicar (snapshot) → Deshacer última acción |  |  |
| IA panel — Enseñar | Empezar a enseñar → hacer cambio en guest → Terminar y crear habilidad → Guardar |  |  |
| IA panel — Imitar | Imitar habilidad en otra carpeta → revisar diff → Aplicar |  |  |
| Servicemenu Dolphin en pantalla | Dolphin → clic derecho en carpeta/archivo → entradas “SofIA ▸ Preguntar aquí / Resumir esto” |  |  |
| IA con clave del usuario (si la aporta) | Configurar tu clave en OpenCode → pregunta simple desde el panel |  |  |
| Calculadora 12+3=15 | Abrir Calculadora: 12 + 3 = → muestra 15 |  |  |
| Gráfica | `glxinfo \| grep "OpenGL renderer"` (anotar renderer: Mesa/Nouveau) |  |  |
| Rendimiento básico 2 GB | VM QEMU 2 GB: arranque a escritorio y `ps aux \| grep genesis-shell` (objetivo < 300 MB, tier Básica sin wallpaper) |  |  |
| Windows intacto | Apagar Genesis, quitar USB, encender normal: Windows arranca intacto |  |  |
