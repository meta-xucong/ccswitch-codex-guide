param(
    [Parameter(Mandatory = $true)]
    [string]$BaseUrl,

    [string]$AllowedModels = "gpt-5.5,gpt-5.4,gpt-5.4-mini",

    [string]$ProviderId = ""
)

$ErrorActionPreference = "Stop"
$env:PYTHONIOENCODING = "utf-8"

$python = @'
import json
import os
import shutil
import sqlite3
import sys
import time
import urllib.request
from pathlib import Path

base_url = sys.argv[1].rstrip("/")
allowed_order = [x.strip() for x in sys.argv[2].split(",") if x.strip()]
provider_id = sys.argv[3]

home = Path(os.environ["USERPROFILE"])
codex = home / ".codex"
config_path = codex / "config.toml"
auth_path = codex / "auth.json"
cache_path = codex / "models_cache.json"
catalog_path = codex / "cc-switch-model-catalog.json"
db_path = home / ".cc-switch" / "cc-switch.db"
stamp = time.strftime("%Y%m%d-%H%M%S")

def backup(path: Path):
    if path.exists():
        dst = path.with_name(path.name + f".availableonly.{stamp}.bak")
        shutil.copy2(path, dst)
        return dst
    return None

auth = json.loads(auth_path.read_text(encoding="utf-8"))
api_key = auth.get("OPENAI_API_KEY")
if not api_key:
    raise SystemExit("auth.json does not contain OPENAI_API_KEY")

req = urllib.request.Request(
    base_url + "/v1/models",
    headers={"Authorization": "Bearer " + api_key},
)
with urllib.request.urlopen(req, timeout=20) as resp:
    upstream = json.loads(resp.read().decode("utf-8", "replace"))

upstream_ids = {
    m.get("id")
    for m in upstream.get("data", [])
    if isinstance(m, dict) and m.get("id")
}
allowed = [m for m in allowed_order if m in upstream_ids]
if not allowed:
    raise SystemExit("None of the allowed models were returned by upstream.")

cache = json.loads(cache_path.read_text(encoding="utf-8"))
source_models = {
    m.get("slug"): m
    for m in cache.get("models", [])
    if isinstance(m, dict) and m.get("slug")
}
template = source_models.get("gpt-5.5") or next(iter(source_models.values()))

models = []
for slug in allowed:
    entry = dict(source_models.get(slug) or template)
    entry["slug"] = slug
    entry["display_name"] = {
        "gpt-5.5": "GPT-5.5",
        "gpt-5.4": "GPT-5.4",
        "gpt-5.4-mini": "GPT-5.4-Mini",
    }.get(slug, slug)
    entry["supported_in_api"] = True
    entry["visibility"] = "list"
    if slug != "gpt-5.4":
        entry["upgrade"] = None
    models.append(entry)

catalog = {
    "fetched_at": cache.get("fetched_at"),
    "etag": cache.get("etag"),
    "client_version": cache.get("client_version"),
    "models": models,
}

backup(cache_path)
backup(catalog_path)
backup(config_path)
catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

config = config_path.read_text(encoding="utf-8")
lines = config.splitlines()
out = []
replaced = False
for line in lines:
    if line.strip().startswith("model_catalog_json"):
        out.append('model_catalog_json = "cc-switch-model-catalog.json"')
        replaced = True
    else:
        out.append(line)
if not replaced:
    insert_at = 0
    for i, line in enumerate(out):
        if line.strip().startswith("review_model") or line.strip().startswith("model ="):
            insert_at = i + 1
    out.insert(insert_at, 'model_catalog_json = "cc-switch-model-catalog.json"')
config_path.write_text("\n".join(out).rstrip() + "\n", encoding="utf-8")

if db_path.exists() and provider_id:
    backup(db_path)
    con = sqlite3.connect(db_path)
    cur = con.cursor()
    cur.execute("select settings_config from providers where id = ?", (provider_id,))
    row = cur.fetchone()
    if row:
        settings = json.loads(row[0])
        settings["modelCatalog"] = {
            "models": [
                {"model": slug, "displayName": {
                    "gpt-5.5": "GPT-5.5",
                    "gpt-5.4": "GPT-5.4",
                    "gpt-5.4-mini": "GPT-5.4-Mini",
                }.get(slug, slug)}
                for slug in allowed
            ]
        }
        cfg = settings.get("config") or ""
        cfg_lines = cfg.splitlines()
        cfg_out = []
        cfg_replaced = False
        for line in cfg_lines:
            if line.strip().startswith("model_catalog_json"):
                cfg_out.append('model_catalog_json = "cc-switch-model-catalog.json"')
                cfg_replaced = True
            else:
                cfg_out.append(line)
        if not cfg_replaced:
            insert_at = 0
            for i, line in enumerate(cfg_out):
                if line.strip().startswith("review_model") or line.strip().startswith("model ="):
                    insert_at = i + 1
            cfg_out.insert(insert_at, 'model_catalog_json = "cc-switch-model-catalog.json"')
        settings["config"] = "\n".join(cfg_out).rstrip() + "\n"
        cur.execute(
            "update providers set settings_config = ? where id = ?",
            (json.dumps(settings, ensure_ascii=False), provider_id),
        )
        con.commit()
    con.close()

print("upstream_models=" + ",".join(sorted(upstream_ids)))
print("visible_models=" + ",".join(allowed))
print("catalog=" + str(catalog_path))
print("Restart Codex Desktop after updating the catalog.")
'@

$python | python - $BaseUrl $AllowedModels $ProviderId
