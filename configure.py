"""Writes this VPS's private settings. Called by setup.ps1: app folder as argument, answers as JSON on stdin.

Uses the dashboard's own code, so the file format is always the right one. Nothing secret is printed.
"""
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(sys.argv[1]) / "dashboard"))
import store     # noqa: E402

a = json.loads(sys.stdin.buffer.read().decode("utf-8-sig"))
if (store.LOCAL / "settings.json").exists():
    sys.exit("settings.json already exists. Nothing was changed.")

store.ensure_folders()
s = store.load_settings()
s["vps_id"] = a["vps_id"]
s["vps_ip"] = a["vps_ip"]
s["terminals_root"] = a["terminals_root"]
s["metaeditor"] = a["metaeditor"]
if a.get("tg_token"):
    s["telegram"]["token"] = a["tg_token"]
if a.get("tg_chat"):
    s["telegram"]["chat_id"] = a["tg_chat"]
if a.get("sheet_url"):
    s["sheets"]["url"] = a["sheet_url"]
    s["sheets"]["key"] = a["sheet_key"]
if len(a["password"]) < 8:
    sys.exit("The password must have at least 8 characters.")
store.save_settings(s)
store.set_password(a["password"])     # only a salted hash is saved
print("Settings saved for VPS %s" % s["vps_id"])
