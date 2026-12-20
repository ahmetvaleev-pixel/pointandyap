"""Connect OpenCode v2 to the locally installed build. Preserve unrelated settings."""
import json
from pathlib import Path
import sys

home = Path.home()
binary = home / "Applications/Point and Yap Local.app/Contents/MacOS/PointAndYap"
path = home / ".config/opencode/opencode.json"
if not binary.is_file():
    sys.exit("Install the local build in ~/Applications first.")
original = path.read_text()
config = json.loads(original)
servers = config["mcp"]["servers"]
entry = servers.setdefault("pointandyap", {})
entry.update(type="local", command=[str(binary), "--mcp"], cwd=str(home), pool=True)
entry.setdefault("environment", {})["POINTANDYAP_SESSIONS"] = str(home / "PointAndYap/sessions")
if json.loads(original) != config:
    if path.read_text() != original:
        sys.exit("Config changed during setup")
    path.write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n")
