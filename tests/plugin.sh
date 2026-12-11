#!/usr/bin/env bash
# Checks the Claude Code marketplace and plugin manifests against each other and against SKILL.md.
# (claude plugin validate does the full check on a machine with Claude Code; see README.)
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
python3 - "$repo" <<'PY'
import json, re, sys, pathlib
root = pathlib.Path(sys.argv[1])
m = json.loads((root / ".claude-plugin/marketplace.json").read_text())
p = json.loads((root / ".claude-plugin/plugin.json").read_text())
def need(c, msg):
    if not c: sys.exit("FAIL: " + msg)
need(all(k in m for k in ("name", "owner", "plugins")) and "name" in m["owner"], "marketplace.json lacks name, owner.name, or plugins")
need(len(m["plugins"]) == 1, "expected one plugin")
e = m["plugins"][0]
need(e["name"] == p["name"] == "hand-it-off", "entry name and plugin.json name must match")
need(e["source"] == "./", "plugin source must be the repo root")
need(e.get("version") == p.get("version"), "versions differ between marketplace.json and plugin.json")
skills = sorted((root / "skills").glob("*/SKILL.md"))
need([s.parent.name for s in skills] == ["hand-it-off"], "expected skills/hand-it-off/SKILL.md")
fm = skills[0].read_text().split("---")[1]
name = re.search(r"^name: (.+)$", fm, re.M).group(1)
desc = re.search(r"^description: (.+)$", fm, re.M).group(1)
need(name == skills[0].parent.name, "SKILL.md name must match its folder (Agent Skills spec)")
need(re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) and len(name) <= 64, "SKILL.md name breaks the Agent Skills name rules")
need(1 <= len(desc) <= 1024, "SKILL.md description must be 1 to 1024 characters")
keys = set(re.findall(r"^([a-z-]+):", fm, re.M))
need(keys <= {"name", "description", "license", "compatibility", "metadata", "allowed-tools"}, "SKILL.md has fields outside the Agent Skills spec: %s" % keys)
cl = (root / "CHANGELOG.md").read_text()
need("## " + p["version"] in cl, "CHANGELOG lacks the plugin version")
print("plugin: manifests and SKILL.md agree")
PY
