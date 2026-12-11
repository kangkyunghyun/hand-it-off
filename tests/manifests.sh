#!/usr/bin/env bash
# Checks SKILL.md against the Agent Skills spec, and the names and versions in the manifests against VERSION.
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
need(not (root / ".claude-plugin/plugin.json").exists(), "no plugin.json: with strict false the marketplace entry is the whole plugin, and Claude Code refuses both")
g = json.loads((root / "gemini-extension.json").read_text())
need(m.get("name") and m.get("owner", {}).get("name") and len(m.get("plugins", [])) == 1, "marketplace.json needs name, owner.name, and one plugin")
e = m["plugins"][0]
need(e["name"] == g["name"] == name, "plugin, extension, and skill names must match")
need(e["source"] == "./" and e.get("strict") is False and e.get("skills") == ["./skills/" + name], "marketplace entry: source ./, strict false, one skills path")
need("version" not in e and "version" not in m.get("metadata", {}), "keep the version out of marketplace.json (VERSION is the one place)")
need(g.get("version") == version, "gemini-extension.json version %s != VERSION %s" % (g.get("version"), version))
need((root / g.get("contextFileName", "GEMINI.md")).exists(), "gemini context file is missing")
need(re.search(r"^## " + re.escape(version) + r"\b", (root / "CHANGELOG.md").read_text(), re.M), "CHANGELOG.md has no section for " + version)
# exit codes: GEMINI.md and the AGENTS.md snippet list exactly the codes in SKILL.md's table
codes = sorted(set(re.findall(r"^\| (\d) \|", text, re.M)))
need(codes, "SKILL.md has no exit code table")
for doc in ("GEMINI.md", "docs/snippets/AGENTS.md"):
    listed = sorted(set(re.findall(r"^\s*- (\d): ", (root / doc).read_text(), re.M)))
    need(listed == codes, "%s lists exit codes %s, SKILL.md has %s" % (doc, listed, codes))
need("--force" in (root / "GEMINI.md").read_text() and "--force" in (root / "docs/snippets/AGENTS.md").read_text(), "exit 5 guidance (retry --force only after the user checked) missing")
# relative links in the Markdown files point at files that exist
import os
for md in [p for p in root.rglob("*.md") if ".git" not in p.parts and "tests" not in p.parts]:
    for target in re.findall(r"\]\(([^)#\s]+)(?:#[^)]*)?\)", md.read_text()):
        if re.match(r"[a-z]+:", target):
            continue
        need((md.parent / target).exists(), "%s links to %s, which does not exist" % (md.relative_to(root), target))
need((root / "LICENSE").exists() and "MIT License" in (root / "LICENSE").read_text(), "LICENSE (MIT) is missing")
print("manifests: SKILL.md, marketplace, extension, and CHANGELOG agree on %s %s" % (name, version))
PY
