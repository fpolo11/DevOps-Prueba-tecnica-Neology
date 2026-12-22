# Constitución

## Objetivo

Llevar la aplicación de estacionamiento desde un entorno local hasta una propuesta productiva en
AWS, demostrando automatización, seguridad, observabilidad y capacidad de recuperación, sin
modificar la funcionalidad de negocio (`PRUEBA_TECNICA.md`).

## Criterios de evaluación

| Área | Puntos | Feature |
|---|---:|---|
| Contenedores y funcionamiento local | 20 | Implementado (ver `roadmap.md`) |
| CI/CD y estrategia de entrega | 20 | 001 |
| Infraestructura como código | 15 | 002 |
| Seguridad | 15 | 003 |
| Observabilidad y SLO | 15 | 004 |
| Respaldo, restauración e incidentes | 10 | 005 |
| Documentación, claridad y calidad | 5 | 006 |

## Principios

1. **Seguro por defecto:** sin secretos versionados, privilegio mínimo y fallar si falta configuración sensible.
2. **Reproducible:** versiones fijas (digest, SHA, lockfiles) y el mismo comando en local y en CI.
3. **Verificable:** cada control tiene una prueba, incluida la negativa (que falle cuando debe fallar).
4. **Simple:** la solución más pequeña que cumple el requisito; nada de plataformas no solicitadas.
5. **Trazable:** cada cambio nace de una spec y termina en commits pequeños con su porqué.

## Restricciones

- Stack: Docker/Compose, GitHub Actions, PostgreSQL, Terraform en AWS. Sin Kubernetes.
- CI implementado; CD propuesto y documentado.
- Terraform debe pasar `fmt`, `validate` y `plan` sin aplicarse en una cuenta real.
- Los comandos de `GUIA_EVALUACION.md` deben seguir funcionando.
- Sin cambios de lógica de negocio ni actualizaciones mayores de frameworks.

## Definición de terminado

- Criterios de aceptación de la spec cumplidos con evidencia.
- `validate` en verde; `security-scan` en verde si aplica.
- Revisión de `code-reviewer` sin hallazgos bloqueantes.
- `tasks.md` y `roadmap.md` actualizados; commit aprobado.
