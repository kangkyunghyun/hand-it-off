# Releasing

1. Bump the version in `VERSION` (semver). Copy it into `gemini-extension.json` (the Claude Code marketplace entry has no version on purpose).
2. Move the `CHANGELOG.md` entries under a `## <version>` heading.
3. Run the checks in AGENTS.md. `tests/manifests.sh` fails if the versions disagree.
4. Merge to `main`, then tag: `git tag v<version> && git push origin v<version>`.
5. The `ci` workflow checks that the tag matches `VERSION` and creates the GitHub Release with the CHANGELOG section as its notes.
