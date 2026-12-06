#!/usr/bin/env python3
"""Validate the verified channel catalog used to bundle platform assets."""

import json
import re
import sys
from pathlib import Path


CHANNEL_PATTERN = re.compile(r"^[a-z0-9_]{1,25}$", re.IGNORECASE)
PLATFORMS = ("twitch", "youtube")


def validate(path: Path) -> dict[str, int]:
    try:
        channels = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"could not read valid JSON from {path}: {error}") from error

    if not isinstance(channels, dict):
        raise ValueError(f"{path} must contain an object with platform channel arrays")
    unknown = set(channels) - set(PLATFORMS)
    if unknown:
        raise ValueError(f"{path} contains unsupported platform keys: {', '.join(sorted(unknown))}")

    counts = {}
    for platform in PLATFORMS:
        entries = channels.get(platform, [])
        if not isinstance(entries, list):
            raise ValueError(f"{path}.{platform} must be an array")
        seen = set()
        for channel in entries:
            if not isinstance(channel, str) or not channel.strip() or len(channel) > 200:
                raise ValueError(f"{path}.{platform} entries must be non-empty strings up to 200 characters")
            if platform == "twitch" and not CHANNEL_PATTERN.fullmatch(channel):
                raise ValueError(
                    f"{path}.twitch entries must be logins (1-25 letters, digits, or underscores)"
                )
            normalized = channel.casefold()
            if normalized in seen:
                raise ValueError(f"{path}.{platform} contains duplicate channel: {channel}")
            seen.add(normalized)
        counts[platform] = len(entries)

    return counts


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: validate_verified_channels.py <verified-channels.json>", file=sys.stderr)
        return 2
    try:
        counts = validate(Path(sys.argv[1]))
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    print(f"Validated {counts['twitch']} Twitch and {counts['youtube']} YouTube channels")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
