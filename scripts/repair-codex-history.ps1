param(
    [string]$ProviderName = "OpenAI"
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
from pathlib import Path

provider_name = sys.argv[1]
home = Path(os.environ["USERPROFILE"])
codex = home / ".codex"
sessions = codex / "sessions"
index_path = codex / "session_index.jsonl"
db_path = codex / "state_5.sqlite"
stamp = time.strftime("%Y%m%d-%H%M%S")

def backup(path: Path):
    if path.exists():
        dst = path.with_name(path.name + f".{stamp}.bak")
        shutil.copy2(path, dst)
        return dst
    return None

def read_first_user_message(path: Path):
    first_user = ""
    updated = None
    title = ""
    with path.open("r", encoding="utf-8") as f:
        for line in f:
            try:
                obj = json.loads(line)
            except Exception:
                continue
            ts = obj.get("timestamp")
            if ts:
                updated = ts
            payload = obj.get("payload")
            if not isinstance(payload, dict):
                continue
            if obj.get("type") == "session_meta":
                title = payload.get("title") or title
            if payload.get("type") == "message" and payload.get("role") == "user":
                content = payload.get("content")
                if isinstance(content, list):
                    parts = [x.get("text", "") for x in content if isinstance(x, dict)]
                    text = "\n".join([x for x in parts if x])
                else:
                    text = str(content or "")
                if text.strip():
                    first_user = text.strip()
                    break
    return first_user or title or path.stem, updated

def normalize_session_meta(path: Path):
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines(keepends=True)
    if not lines:
        return False
    try:
        first = json.loads(lines[0])
    except Exception:
        return False
    if first.get("type") != "session_meta" or not isinstance(first.get("payload"), dict):
        return False
    payload = first["payload"]
    changed = False
    if isinstance(payload.get("model_provider"), str) and payload["model_provider"].lower() == "openai":
        if payload["model_provider"] != provider_name:
            payload["model_provider"] = provider_name
            changed = True
    if not payload.get("thread_source"):
        payload["thread_source"] = "user"
        changed = True
    if changed:
        backup(path)
        lines[0] = json.dumps(first, ensure_ascii=False, separators=(",", ":")) + "\n"
        path.write_text("".join(lines), encoding="utf-8", newline="")
    return changed

session_files = sorted(sessions.rglob("*.jsonl")) if sessions.exists() else []

backup(index_path)
with index_path.open("w", encoding="utf-8", newline="\n") as out:
    for path in session_files:
        name = path.name
        if "rollout-" not in name:
            continue
        thread_id = path.stem.split("-")[-5:]
        # UUID is the last five dash-separated pieces in rollout filenames.
        thread_id = "-".join(thread_id)
        title, updated = read_first_user_message(path)
        if not updated:
            updated = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(path.stat().st_mtime))
        out.write(json.dumps({
            "id": thread_id,
            "thread_name": title[:120],
            "updated_at": updated
        }, ensure_ascii=False) + "\n")

changed_meta = sum(1 for path in session_files if normalize_session_meta(path))

if db_path.exists():
    backup(db_path)
    con = sqlite3.connect(db_path)
    cur = con.cursor()
    cur.execute("""
        update threads
        set has_user_event = 1
        where archived = 0
          and first_user_message is not null
          and length(trim(first_user_message)) > 0
    """)
    cur.execute("""
        update threads
        set model_provider = ?
        where archived = 0
          and lower(coalesce(model_provider, '')) = 'openai'
    """, (provider_name,))
    cur.execute("""
        update threads
        set thread_source = 'user'
        where archived = 0
          and has_user_event = 1
          and coalesce(thread_source, '') = ''
    """)
    con.commit()
    cur.execute("select count(*) from threads where archived = 0 and has_user_event = 1")
    visible = cur.fetchone()[0]
    con.close()
else:
    visible = "no state_5.sqlite"

print(f"session_files={len(session_files)}")
print(f"session_meta_changed={changed_meta}")
print(f"visible_threads={visible}")
print("Restart Codex Desktop after repair.")
'@

$python | python - $ProviderName

