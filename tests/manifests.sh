#!/usr/bin/env bash
# Checks SKILL.md against the Agent Skills spec, and the version and names in every manifest against VERSION.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
python3 - "$repo" <<'PY'
import json, re, sys, pathlib
root = pathlib.Path(sys.argv[1])
def need(c, msg):
    if not c: sys.exit("FAIL: " + msg)
version = (root / "VERSION").read_text().strip()
need(re.fullmatch(r"\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?", version), "VERSION is not semver: " + version)

# SKILL.md frontmatter (https://agentskills.io/specification)
skills = sorted((root / "skills").glob("*/SKILL.md"))
need([s.parent.name for s in skills] == ["hand-it-off"], "expected exactly skills/hand-it-off/SKILL.md")
text = skills[0].read_text()
need(text.startswith("---\n"), "SKILL.md must start with frontmatter")
fm = text.split("---\n")[1]
fields = dict(re.findall(r"^([a-z-]+): (.*)$", fm, re.M))
need(set(fields) <= {"name", "description", "license", "compatibility", "metadata", "allowed-tools"}, "SKILL.md has fields outside the spec: %s" % sorted(fields))
name, desc = fields.get("name", ""), fields.get("description", "")
need(name == skills[0].parent.name, "name must match the folder name")
need(re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) and len(name) <= 64, "name must be kebab-case, at most 64 characters")
need(1 <= len(desc) <= 1024, "description must be 1 to 1024 characters (is %d)" % len(desc))

# manifests
m = json.loads((root / ".claude-plugin/marketplace.json").read_text())
p = json.loads((root / ".claude-plugin/plugin.json").read_text())
g = json.loads((root / "gemini-extension.json").read_text())
need(m.get("name") and m.get("owner", {}).get("name") and len(m.get("plugins", [])) == 1, "marketplace.json needs name, owner.name, and one plugin")
e = m["plugins"][0]
need(e["name"] == p["name"] == g["name"] == name, "plugin, extension, and skill names must match")
need(e["source"] == "./" and e.get("strict") is False and e.get("skills") == ["./skills/" + name], "marketplace entry: source ./, strict false, one skills path")
need("version" not in e and "version" not in m.get("metadata", {}), "keep the version out of marketplace.json (VERSION is the one place)")
need(p.get("version") == version, "plugin.json version %s != VERSION %s" % (p.get("version"), version))
need(g.get("version") == version, "gemini-extension.json version %s != VERSION %s" % (g.get("version"), version))
need((root / g.get("contextFileName", "GEMINI.md")).exists(), "gemini context file is missing")
need(re.search(r"^## " + re.escape(version) + r"\b", (root / "CHANGELOG.md").read_text(), re.M), "CHANGELOG.md has no section for " + version)
print("manifests: SKILL.md, plugin, extension, and CHANGELOG agree on %s %s" % (name, version))
PY
