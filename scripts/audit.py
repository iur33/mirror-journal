#!/usr/bin/env python3
"""Check the Git index (or an exported tree) without printing any matching content."""
from pathlib import Path
import json
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
RULES = {
    "host path": r"(?:/Users/|/home/|[A-Za-z]:\\Users\\)[\w.-]+",
    "private document link": r"(?:docs|drive)\.google\.com/(?:[^/\s]+/)*d/[\w-]{12,}|drive\.google\.com/(?:drive/)?(?:folders/|open\?)",
    "account address": r"[\w.+-]+@[\w.-]+\.(?!invalid\b)[a-zA-Z]{2,}",
    "key material": r"-----BEGIN (?:[A-Z0-9]+ )*(?:PRIVATE KEY-----|CERTIFICATE-----\s*[A-Za-z0-9+/]{16})",
    "token": r"(?:sk-|ghp_|AIza|ya29\.|xox[baprs]-)[A-Za-z0-9_.-]{16,}",
    "credential JSON": r'"(?:private_key|private_key_id|client_secret|refresh_token)"\s*:',
    "literal document ID": r'"documentID"\s*:\s*"[A-Za-z0-9_-]{20,}"',
    "local hostname": r"\b[\w.-]+\.(?:lan|local)\b",
}
ALLOWED = {".gitignore", "Makefile", "README.md", "SECURITY.md", "LICENSE",
           "CONTRIBUTING.md", ".github/workflows/macos.yml",
           "examples/config.example.json", "examples/observation.json"}
TYPES = {"Sources": {".swift", ".c", ".h"}, "Tests": {".swift", ".sh"},
         "docs": {".md"}, "templates": {".md"}, "scripts": {".py", ".sh"}}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def files():
    if (ROOT / ".git").exists():
        for row in git("ls-files", "-s", "-z").split(b"\0"):
            if not row:
                continue
            meta, path = row.split(b"\t", 1)
            mode, obj, stage = meta.split()
            if stage != b"0" or mode not in (b"100644", b"100755"):
                raise ValueError("unmerged files, links, or submodules are not accepted")
            yield Path(path.decode()), git("cat-file", "blob", obj.decode())
    else:
        for path in sorted(ROOT.rglob("*")):
            rel = path.relative_to(ROOT)
            if rel.parts[0] == ".build" or rel.name == ".DS_Store":
                continue
            if path.is_symlink():
                raise ValueError("unexpected link")
            if path.is_file():
                yield rel, path.read_bytes()


def main():
    checked, issues = set(), []
    for path, raw in files():
        name = path.as_posix()
        checked.add(name)
        if name not in ALLOWED and path.suffix not in TYPES.get(path.parts[0], set()):
            issues.append((name, "unexpected path"))
            continue
        if b"\0" in raw or len(raw) > 250000:
            issues.append((name, "unexpected binary or size"))
            continue
        text = raw.decode("utf-8")
        if name == "examples/config.example.json":
            if json.loads(text) != dict(documentID="<YOUR_DOCUMENT_ID>",
                     documentTitle="<EXACT_DOCUMENT_TITLE>",serviceAccount="<SERVICE_ACCOUNT_EMAIL>",
                     timeZone="Asia/Shanghai"):
                issues.append((name, "template must contain placeholders only"))
        for label, pattern in RULES.items():
            if re.search(pattern, text, re.I):
                issues.append((name, label))
    if not {"README.md", "examples/config.example.json", "Sources/Journal.swift"} <= checked:
        raise ValueError("release files missing from index or export")
    for name, label in issues:
        print(name, label, file=sys.stderr)
    if issues:
        sys.exit(1)
    print(f"Privacy checks passed for {len(checked)} files. Review prose and examples manually too.")


if __name__ == "__main__":
    main()
