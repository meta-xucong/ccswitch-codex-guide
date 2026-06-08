# CC Switch + Codex Desktop Guide

This repository documents a repeatable Windows workflow for using CC Switch with Codex Desktop while keeping three things under control:

- switching Codex between the official login profile and an API-key profile
- recovering local Codex chat history after an auth/provider switch
- showing only models that the current upstream API actually returns

The examples use PowerShell and Windows paths. Replace every placeholder such as `<API_KEY>` and `<BASE_URL>` with your own values. Never commit real API keys.

## What This Solves

Codex Desktop stores configuration in `%USERPROFILE%\.codex`. CC Switch can write a Codex provider, but a few local state files can lag behind after switching from official ChatGPT/OAuth login to API-key mode:

- `auth.json` changes identity from official login tokens to `OPENAI_API_KEY`.
- `state_5.sqlite` can contain old threads that are not visible because `has_user_event` or provider metadata is stale.
- session `.jsonl` files can still say `model_provider = "openai"` while the active config uses `OpenAI`.
- `models_cache.json` and tool schemas can still list old models that the upstream API no longer serves.

The workflow here keeps the API profile active while restoring old local history and constraining the visible model list.

## Files In This Repo

- [scripts/codex-switch.ps1](scripts/codex-switch.ps1): switch Codex between saved `official` and `api` profiles.
- [scripts/repair-codex-history.ps1](scripts/repair-codex-history.ps1): rebuild local history visibility from session files and normalize provider metadata.
- [scripts/update-codex-model-catalog.ps1](scripts/update-codex-model-catalog.ps1): query the active upstream `/v1/models` endpoint and generate `cc-switch-model-catalog.json`.
- [docs/troubleshooting.md](docs/troubleshooting.md): symptoms and checks.

## 1. Install CC Switch

Install CC Switch from the upstream project or its release package:

```powershell
git clone https://github.com/farion1231/cc-switch.git
```

If GitHub `git clone` is slow on Windows, downloading the release installer or source ZIP is fine. After installation, start CC Switch once so it creates its local data directory:

```text
%USERPROFILE%\.cc-switch\cc-switch.db
```

## 2. Configure A Codex API Provider

A Codex API profile needs two files:

```text
%USERPROFILE%\.codex\config.toml
%USERPROFILE%\.codex\auth.json
```

Example `config.toml`:

```toml
model_provider = "OpenAI"
model = "gpt-5.5"
review_model = "gpt-5.5"
model_reasoning_effort = "xhigh"
disable_response_storage = true
network_access = "enabled"
windows_wsl_setup_acknowledged = true

[features]
goals = true

[model_providers.OpenAI]
name = "OpenAI"
base_url = "https://example.com"
wire_api = "responses"
requires_openai_auth = true
```

Example `auth.json`:

```json
{
  "OPENAI_API_KEY": "<API_KEY>"
}
```

For OpenAI-compatible upstreams, check both endpoint shape and reachability:

```powershell
$headers = @{ Authorization = "Bearer <API_KEY>" }
Invoke-RestMethod -Headers $headers -Uri "https://example.com/v1/models"
```

## 3. Save Official And API Profiles

Create profile files under:

```text
%USERPROFILE%\.codex\profiles
```

Suggested layout:

```text
official.config.toml
official.auth.json
api.config.toml
api.auth.json
```

Use [scripts/codex-switch.ps1](scripts/codex-switch.ps1) to switch:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\codex-switch.ps1 status
powershell -ExecutionPolicy Bypass -File .\scripts\codex-switch.ps1 api
powershell -ExecutionPolicy Bypass -File .\scripts\codex-switch.ps1 official
```

Restart Codex Desktop after switching. Running Codex processes cache config and model state.

## 4. Recover Local Chat History

Local history lives mainly in:

```text
%USERPROFILE%\.codex\sessions
%USERPROFILE%\.codex\session_index.jsonl
%USERPROFILE%\.codex\state_5.sqlite
```

If old chats still exist in `sessions` but do not appear in the app, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\repair-codex-history.ps1
```

The repair does three things:

- rebuilds `session_index.jsonl` from rollout `.jsonl` files
- marks non-archived user threads as visible in `state_5.sqlite`
- normalizes old `session_meta.model_provider = "openai"` to the active provider name, usually `OpenAI`

The script creates timestamped `.bak` files before modifying local state.

## 5. Show Only Upstream-Available Models

The active API may return fewer models than Codex Desktop's local model cache. To force Codex to show only upstream-available models, generate a local model catalog:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\update-codex-model-catalog.ps1 `
  -BaseUrl "https://example.com" `
  -AllowedModels "gpt-5.5,gpt-5.4,gpt-5.4-mini" `
  -ProviderId "<CC_SWITCH_PROVIDER_ID>"
```

This writes:

```text
%USERPROFILE%\.codex\cc-switch-model-catalog.json
```

and adds this to `config.toml`:

```toml
model_catalog_json = "cc-switch-model-catalog.json"
```

After restarting Codex Desktop, the model picker should follow the generated catalog instead of stale cached entries.

`-ProviderId` is optional. Pass it when you want the script to also update CC Switch's provider record so future switches preserve the generated model catalog.

## 6. Verify Current State

Check the active Codex profile:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\codex-switch.ps1 status
```

Check upstream models:

```powershell
$auth = Get-Content "$env:USERPROFILE\.codex\auth.json" -Raw | ConvertFrom-Json
$headers = @{ Authorization = "Bearer $($auth.OPENAI_API_KEY)" }
Invoke-RestMethod -Headers $headers -Uri "https://example.com/v1/models" |
  Select-Object -ExpandProperty data |
  Select-Object -ExpandProperty id
```

Check local catalog:

```powershell
Get-Content "$env:USERPROFILE\.codex\cc-switch-model-catalog.json" -Raw | ConvertFrom-Json |
  Select-Object -ExpandProperty models |
  Select-Object slug, display_name
```

## Safety Notes

- Do not publish real `auth.json`, API keys, OAuth tokens, `state_5.sqlite`, logs, or session files.
- Treat `sessions/*.jsonl` as private conversation history.
- Prefer copying profile files over editing live config by hand.
- Always fully quit Codex Desktop before deep database repair if the app keeps rewriting state.
- Keep history repair local; do not rewrite old conversation content unless you know exactly why.
