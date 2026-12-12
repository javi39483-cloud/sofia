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

- Spec aprobada: `docs/specs/2026-12-08-genesis-design.md` (aprobada por el usuario).
- En construcción.
- Task 1 en curso: base del proyecto + tests del inspector iOS.
