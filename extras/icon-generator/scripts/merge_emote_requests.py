#!/usr/bin/env python3
"""Merge pending emote/badge requests into the verified channel catalog.

Used by the weekly "Open emote request PR" GitHub Actions workflow: takes the list of
{platform, name} requests drained from the relay and appends any genuinely new ones to
verified-channels.json, in place. Existing entries are never reordered or removed - only
new ones are appended, to keep the PR diff minimal.
"""

import json
import re
import sys
from pathlib import Path

CHANNEL_PATTERN = re.compile(r"^[a-z0-9_]{1,25}$", re.IGNORECASE)
PLATFORMS = ("twitch", "youtube")


def normalize(platform: str, name: str) -> str:
    name = name.strip().lower()
    if platform == "twitch":
        return name.lstrip("@")
    return name if name.startswith("@") else f"@{name}"


def main() -> int:
    if len(sys.argv) != 3:
        print("Usage: merge_emote_requests.py <verified-channels.json> <pending.json>", file=sys.stderr)
        return 2

    catalogue_path = Path(sys.argv[1])
    pending_path = Path(sys.argv[2])

    catalogue = json.loads(catalogue_path.read_text(encoding="utf-8"))
    pending = json.loads(pending_path.read_text(encoding="utf-8"))

    added = []
    for request in pending:
        platform = request.get("platform")
        name = request.get("name", "")
        if platform not in PLATFORMS or not name:
            continue

        normalized = normalize(platform, name)
        if platform == "twitch" and not CHANNEL_PATTERN.fullmatch(normalized):
            continue

        existing = {normalize(platform, c) for c in catalogue.get(platform, [])}
        if normalized in existing:
            continue

        catalogue.setdefault(platform, []).append(normalized)
        added.append(f"{platform}:{normalized}")

    if not added:
        print("no new channels")
        return 0

    catalogue_path.write_text(json.dumps(catalogue, indent=2) + "\n", encoding="utf-8")
    print("\n".join(added))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
