# Spec Driven Development

`spec/` es la fuente formal de alcance, decisiones y seguimiento de cada cambio.

## Estructura

```text
spec/
├── README.md          # este archivo: flujo y plantillas
├── constitution.md    # objetivo, principios, restricciones y definición de terminado
├── roadmap.md         # estado de las features y backlog
└── features/
    └── NNN-nombre/
        ├── spec.md    # qué, por qué, alcance, diseño y criterios de aceptación
        └── tasks.md   # tareas verificables y evidencia
```

## Flujo

1. `trd` crea `spec.md` y `tasks.md` para la siguiente entrada del roadmap.
2. `change` evalúa impacto y propone commits. El alcance se aprueba antes de implementar.
3. `engineer` implementa y valida (`validate`, `security-scan`).
4. `code-reviewer` verifica criterios de aceptación sobre el diff.
5. Commit aprobado. Se actualizan `tasks.md` y `roadmap.md`.

Estados: `Propuesta` → `Aprobada` → `En implementación` → `Implementada` (o `Pausada`).

## Plantilla: `spec.md`

```markdown
# NNN - Título

- **Estado:** Propuesta
- **Requisito:** PRUEBA_TECNICA.md § <sección> (<puntos> pts)

## Contexto y problema
Situación actual y por qué hay que cambiarla.

## Objetivo
Una o dos frases.

## Alcance
- Incluye: …
- No incluye: …

## Diseño
Decisiones técnicas y alternativas descartadas (breve).

## Criterios de aceptación
- [ ] CA1: <condición> — verificación: `<comando>` → <resultado esperado>

## Riesgos
Riesgo, impacto y mitigación.
```

## Plantilla: `tasks.md`

```markdown
# Tasks - NNN

- [ ] T1 <tarea concreta>
- [ ] T2 Validación: `validate` / `security-scan`

## Evidencia
| Comando | Resultado |
|---|---|
```

No incluir secretos, credenciales ni datos reales en las specs.
