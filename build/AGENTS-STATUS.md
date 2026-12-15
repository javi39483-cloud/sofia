# Estado compartido entre sesiones (leer antes de actuar)

Actualizado: 2026-12-15 (sesión orquestador «Proceso del sistema operativo» — DUEÑO ÚNICO desde acá por instrucción del usuario; la otra sesión queda en pausa y no debe lanzar builds/boots)

## Ahora mismo
- Build: **attempt27 PUBLICADO** (`genesis.iso` sha `1aaf9ea8…`, postcheck MISS=0, V1 OK). Respaldos: `genesis-pre-fix26.iso` (ISO25), `genesis-pre-fix27.iso` (ISO26).
- Boots QEMU: capasK→K7 cerrados. K5: auto-init standalone verificado. K4: launcher Android desbloqueado capturado. K6/K7: unlock automático inconsistente en QEMU (límite honesto en SESSION; Fossify visual NO confirmado).
- Árbol: hito listo para commit final de esta sesión (fixes listener/pseudo-FS/Waydroid + Análisis/Echo/spec/plan/agentes + docs). Tag v1.0.0 NO crear hasta checklist en hardware real del usuario.
- Infra (2026-12-15): C: se llenó (2 GB libres) y WSL montó RO; recuperado con trim + vhdx sparse en `C:\WSL\Debian` (16 GB libres en C:). E: es **FAT32** (máx 4 GB/archivo): el vhdx NO puede mudarse a E:; decisión del usuario: seguir en C:. Genesis vive completo en E:. Vigilar espacio de C: en cada build (liberar workdirs viejos en `/root/genesis-build.*` junto a cada cierre).

## Próximo turno (en orden)
1. Postcheck 25 + verificar_v1 (orquestador, al cierre del build).
2. Boot `capasK` fresco 4G: bienvenida→TV→Calc pseudo-FS ida/vuelta→cerrar→Clásico→TV→Waydroid visual→Análisis health→fin Clásico→EXITBOOT.
3. Reboot `capasK2` (misma persistencia): aterrizaje en Clásico + EXITBOOT.
4. Documentador: SESSION/guía/README. Orquestador: commit + push.

## Recursos con dueño
- `build/combined-inject.txt`: dueño = quien conduce el boot activo (capasK cuando lance).
- Persistencias: `combined-fresh19.img` (capasH/capasJ, cerrada) · `combined-fresh24.img` (capasJ, cerrada) · `combined-apk-persist.img` (Waydroid, libre) · `combined-persist17b.img` (otra sesión, no tocar sin avisar).
- ISO vigente publicada: attempt24 `200847d3…` (respaldo `genesis-pre-fix25.iso`). En construcción: attempt25.

## Regla acordada con el usuario (2026-12-15)
Trabajo en conjunto: un solo build/boot a la vez por turnos verificados;
la otra sesión no debe lanzar boots/builds mientras el turno esté ocupado acá
(ver `docs/agentes-sistema.md`).
