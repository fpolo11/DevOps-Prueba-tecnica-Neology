# 000 - Base de Spec Driven Development

- **Estado:** En implementación
- **Requisito:** PRUEBA_TECNICA.md § Entregables (documentación de arquitectura y decisiones) y
  § Consideraciones de entrega (commits pequeños y comprensibles)

## Contexto y problema

Los cambios se venían haciendo sin un registro formal de alcance, criterios ni decisiones. Para
las áreas restantes (CI, IaC, seguridad, observabilidad y recuperación) hace falta un flujo
repetible que deje trazabilidad entre requisito, cambio, validación y commit.

## Objetivo

Establecer un flujo SDD ligero para Claude Code, con reglas de proyecto, roles, validaciones
reutilizables y una estructura de specs con backlog.

## Alcance

- Incluye: `CLAUDE.md`; agentes `trd`, `change`, `engineer` y `code-reviewer`; skills `validate`
  y `security-scan`; `.claude/settings.json` con permisos; `spec/README.md`, `constitution.md`,
  `roadmap.md`; entradas de `.gitignore` para archivos personales de Claude.
- No incluye: soporte para otras herramientas, servidores MCP, hooks ni automatizaciones de sincronización.

## Diseño

- `CLAUDE.md` como instrucción única de proyecto, por debajo de 200 líneas.
- Agentes en `.claude/agents/*.md`. `change` y `code-reviewer` son de solo lectura; `trd` escribe
  solo en `spec/features/`.
- Skills en `.claude/skills/<nombre>/SKILL.md`, invocables como `/validate` y `/security-scan`.
- `settings.json` niega la lectura de `.env`, llaves y estado de Terraform, y pide confirmación
  para commits, push, `terraform apply/destroy` y borrado de volúmenes.
- MCP descartado: no hay integración externa que aporte contexto que el repositorio no tenga.

## Criterios de aceptación

- [ ] CA1: `CLAUDE.md` existe y tiene menos de 200 líneas — `wc -l CLAUDE.md`.
- [ ] CA2: los cuatro agentes tienen frontmatter válido con `name` y `description` — `head -5 .claude/agents/*.md`.
- [ ] CA3: las dos skills tienen frontmatter con `name` y `description` — `head -4 .claude/skills/*/SKILL.md`.
- [ ] CA4: `.claude/settings.json` es JSON válido — `python3 -m json.tool .claude/settings.json`.
- [ ] CA5: los archivos personales de Claude están ignorados — `git check-ignore CLAUDE.local.md .claude/settings.local.json`.
- [ ] CA6: `roadmap.md` refleja los commits ya integrados y el backlog de las áreas pendientes.
- [ ] CA7: el commit incluye solo archivos de esta feature (sin cambios de CI en curso).

## Riesgos

- Exceso de proceso para cambios pequeños — mitigación: `change` + commit para cambios triviales.
- Desfase entre versiones de `security-scan` y el workflow — mitigación: nota explícita en la skill.
