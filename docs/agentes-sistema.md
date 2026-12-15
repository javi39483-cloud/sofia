# Sistema de subagentes de Genesis — protocolo de trabajo

Objetivo: una sola implementación coherente, sin redundancias ni colisiones
entre sesiones. Aprobado por el usuario el 2026-12-15.

## Roles

| Rol | Quién | Puede | No puede |
|---|---|---|---|
| **Orquestador** | sesión principal (esta) | planificar, asignar, verificar retornos, commitear | implementar en paralelo con otro escritor |
| **Explorador** | subagente read-only | leer código/logs, mapear, citar evidencia | editar árbol, lanzar builds/boots |
| **Implementador** | subagente fresco por tarea (`fixer`/`systematic-implementer`) | editar **solo** los archivos de su brief | tocar otros archivos, commitear, hacer builds/boots |
| **Revisor** | orquestador o subagente `reviewer` | releer el diff contra spec/plan y aprobar o pedir ajuste | — |
| **Verificador** | orquestador (turno conjunto) | builds y boots con compuertas, postchecks | lanzar si hay otro build/boot activo |
| **Documentador** | subagente `fixer` acotado | SESSION/guía/README al cierre | cambiar código |

## Reglas anti-colisión (obligatorias)

1. **Un solo escritor a la vez** sobre el árbol: mientras un implementador
   trabaja, nadie más edita. Los exploradores leen en paralelo sin problema.
2. **Un solo build o boot a la vez**: antes de lanzar, compuerta anclada
   (`pgrep` sin qemu/harness/build-iso) y estable ~40 s si viene de otra sesión.
3. **Archivo de inyección único en dueño**: quien conduce un boot es el único
   que escribe `build/combined-inject.txt` durante ese boot.
4. **Persistencias con dueño**: cada imagen de persistencia la usa un solo boot;
   el dueño se anota en `build/AGENTS-STATUS.md`.
5. **Estado compartido**: antes de lanzar algo, leer `build/AGENTS-STATUS.md`;
   al terminar, actualizarlo (tarea, dueño, próximo paso). Si está ocupado,
   esperar turno o hacer trabajo read-only.
6. **Retorno = afirmación**: el orquestador verifica en el archivo/log real lo
   que cada subagente declara antes de darlo por hecho.
7. **Commits**: solo el orquestador, un commit por hito verificado, con los
   archivos exactos del plan (nada de `git add -A` ciego).

## Flujo por unidad de trabajo

1. Orquestador extrae la unidad del plan/spec con texto completo.
2. Despacha **un** implementador con brief acotado (archivos exactos + check).
3. Verifica el retorno en el archivo (diff puntual + check).
4. Si aplica, revisor de spec/calidad; el implementador corrige y se re-revisa.
5. Verificación en VM/build solo por el turno del Verificador.
6. Documentador cierra SESSION/guía; orquestador commitea.

## Cola actual (2026-12-15)

- [~] Build 25 en curso (turno conjunto) → postcheck.
- [ ] Boot `capasK`: cerrar→Clásico, pseudo-FS ida/vuelta, Waydroid visual, Análisis SofIA, fin en Clásico.
- [ ] Reboot `capasK2`: aterriza en Clásico.
- [ ] Docs + commit final del hito (capas + fixes + Echo tools + Análisis).
