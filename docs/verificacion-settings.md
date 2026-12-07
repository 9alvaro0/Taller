# Verificación de `--settings` y payload de hooks

Fecha: 2026-12-07 · Claude Code 2.1.337 · ejecutado por el usuario en su terminal.

## Resultado: los hooks de `--settings` se SUMAN

Experimento en una carpeta temporal: un hook `PreToolUse` en `.claude/settings.json` del proyecto y otro en `extra.json`, cargado con `claude -p "…" --settings extra.json --allowedTools Read`. Se escribieron los dos logs, así que se ejecutaron ambos hooks.

Consecuencia: Taller carga sus hooks con `--settings` y nunca toca `~/.claude/settings.json`. La Task 4b (instalador global) se omite.

## Payloads observados

- `SessionStart`: `session_id`, `transcript_path`, `cwd`, `hook_event_name`, `source` (`"startup"`).
- `PreToolUse`: `session_id`, `transcript_path`, `cwd`, `prompt_id`, `permission_mode`, `effort`, `hook_event_name`, `tool_name` (p. ej. `"Read"`), `tool_input` (p. ej. `{"file_path": "…", "limit": 5}`), `tool_use_id`.
- `Notification`: **no observado** (no se puede provocar en modo `-p`). Se asume `message` y, si existe, `notification_type`. El recordatorio de inactividad se detecta por `notification_type == "idle_prompt"` o un mensaje que contenga `"waiting for your input"`.
