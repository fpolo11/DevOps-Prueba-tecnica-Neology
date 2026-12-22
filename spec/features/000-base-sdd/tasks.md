# Tasks - 000

- [x] T1 Crear `CLAUDE.md` con contexto, stack, flujo, reglas, comandos y decisiones vigentes.
- [x] T2 Crear agentes `trd`, `change`, `engineer` y `code-reviewer`.
- [x] T3 Crear skills `validate` y `security-scan`.
- [x] T4 Crear `.claude/settings.json` con permisos `deny` y `ask`.
- [x] T5 Crear `spec/README.md`, `spec/constitution.md` y `spec/roadmap.md`.
- [x] T6 Ignorar `CLAUDE.local.md` y `.claude/settings.local.json`.
- [x] T7 Validar criterios de aceptación y hacer commit.

## Evidencia

| Comando | Resultado |
|---|---|
| `wc -l CLAUDE.md` | 89 líneas |
| `head -5 .claude/agents/*.md` | 4 agentes con `name` y `description` |
| `head -4 .claude/skills/*/SKILL.md` | 2 skills con `name` y `description` |
| `python3 -m json.tool .claude/settings.json` | JSON válido |
| `git check-ignore CLAUDE.local.md .claude/settings.local.json` | Ambos ignorados (`.gitignore:18-19`) |
| `git show --stat ca6e156` | 14 archivos; skills y agentes cargados por Claude Code |
