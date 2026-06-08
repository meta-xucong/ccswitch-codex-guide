# Troubleshooting

## API Profile Is Active But Old History Disappeared

Check whether local sessions still exist:

```powershell
Get-ChildItem "$env:USERPROFILE\.codex\sessions" -Recurse -Filter "*.jsonl"
```

If they exist, repair the index and SQLite state:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\repair-codex-history.ps1
```

Fully quit Codex Desktop after the repair. If the app is still running, it may rewrite `state_5.sqlite` from in-memory metadata.

## Sidebar Titles Show `<environment_context>` Or `AGENTS.md instructions`

Symptom: after repairing history, the left sidebar shows structured context blocks instead of human-readable chat titles, for example:

```text
<environment_context>
  <cwd>...</cwd>
```

or:

```text
# AGENTS.md instructions for ...
<INSTRUCTIONS>
```

Root cause: newer Codex rollout files can store environment metadata and project instructions as early `user` messages. A naive history repair that uses the first `user` message as the title will copy those structured blocks into `session_index.jsonl`.

Fix: run the current `repair-codex-history.ps1`. It prefers `state_5.sqlite.threads.title` when available, and only falls back to rollout messages after filtering structured context blocks.

Quick verification:

```powershell
$bad = Get-Content "$env:USERPROFILE\.codex\session_index.jsonl" |
  Where-Object { $_ -match '<environment_context>|<INSTRUCTIONS>|# AGENTS\.md instructions' }
$bad.Count
```

The expected result is `0`. Restart Codex Desktop after the index is rewritten.

## Model List Shows A Removed Model

First verify the upstream:

```powershell
$auth = Get-Content "$env:USERPROFILE\.codex\auth.json" -Raw | ConvertFrom-Json
$headers = @{ Authorization = "Bearer $($auth.OPENAI_API_KEY)" }
Invoke-RestMethod -Headers $headers -Uri "https://example.com/v1/models" |
  Select-Object -ExpandProperty data |
  Select-Object -ExpandProperty id
```

If the upstream does not return the old model, generate a local catalog:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\update-codex-model-catalog.ps1 `
  -BaseUrl "https://example.com" `
  -AllowedModels "gpt-5.5,gpt-5.4,gpt-5.4-mini" `
  -ProviderId "<CC_SWITCH_PROVIDER_ID>"
```

Restart Codex Desktop. The picker is loaded at startup.

## CC Switch Switches Back But Model Catalog Disappears

CC Switch keeps its own provider state in:

```text
%USERPROFILE%\.cc-switch\cc-switch.db
```

The model catalog must be preserved in the provider's `settings_config.modelCatalog`, not only in live `config.toml`. The catalog update script updates both live Codex files and the CC Switch provider record.

## Keep Secrets Out Of Git

Never commit these files:

```text
%USERPROFILE%\.codex\auth.json
%USERPROFILE%\.codex\sessions
%USERPROFILE%\.codex\state_5.sqlite
%USERPROFILE%\.cc-switch\cc-switch.db
```

Use placeholders in documentation:

```text
<API_KEY>
https://example.com
```
