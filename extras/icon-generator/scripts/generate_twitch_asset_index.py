#!/usr/bin/env python3
"""Build the Lua lookup table for bundled Twitch emotes."""

import json
import struct
import sys
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[3]
RESOURCE_ROOT = ROOT / "runestream-plugin" / "resources" / "twitch"


def lua_string(value: str) -> str:
    escaped = []
    for char in value:
        if char == "\\":
            escaped.append("\\\\")
        elif char == '"':
            escaped.append('\\"')
        elif char == "\n":
            escaped.append("\\n")
        elif char == "\r":
            escaped.append("\\r")
        elif char == "\t":
            escaped.append("\\t")
        elif ord(char) < 32 or ord(char) == 127:
            escaped.append(f"\\{ord(char):03d}")
        else:
            escaped.append(char)
    return '"' + "".join(escaped) + '"'


def asset_frames(emote: dict[str, Any]) -> list[dict[str, Any]]:
    frames = emote.get("frames")
    if isinstance(frames, list) and frames:
        return [
            {"file": frame.get("file"), "durationMs": frame.get("durationMs") or 100}
            for frame in frames
            if isinstance(frame, dict)
        ]
    if emote.get("file"):
        return [{"file": emote["file"], "durationMs": 100}]
    return []


def png_dimensions(resource_path: str) -> tuple[int, int] | None:
    relative = resource_path.removeprefix("twitch/").replace("\\", "/")
    try:
        header = (RESOURCE_ROOT / relative).read_bytes()[:24]
    except OSError:
        return None
    if len(header) < 24 or header[1:4] != b"PNG":
        return None
    return struct.unpack(">II", header[16:24])


def read_manifest(path: Path) -> dict[str, Any] | None:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None
    if not isinstance(value, dict):
        raise ValueError(f"manifest must be a JSON object: {path}")
    return value


def render_emotes(emotes: Any, prefix: str) -> str:
    rows = []
    for emote in emotes or []:
        if not isinstance(emote, dict) or not emote.get("id"):
            continue
        frame_rows = []
        for frame in asset_frames(emote):
            if not frame.get("file"):
                continue
            resource_path = f"{prefix}/{frame['file']}".replace("\\", "/")
            dimensions = png_dimensions(resource_path) or (30, 30)
            try:
                duration = int(float(frame.get("durationMs") or 100))
            except (TypeError, ValueError):
                duration = 100
            frame_rows.append(
                "            { path = "
                + lua_string(resource_path)
                + f", width = {dimensions[0]}, height = {dimensions[1]}, durationMs = {duration} }},"
            )
        if frame_rows:
            rows.append(
                "        ["
                + lua_string(str(emote["id"]))
                + "] = { frames = {\n"
                + "\n".join(frame_rows)
                + "\n        } },"
            )
    return "\n".join(rows)


def build_index() -> str:
    global_manifest = read_manifest(RESOURCE_ROOT / "global" / "emotes.json")
    channel_root = RESOURCE_ROOT / "channels"
    channels = []
    if channel_root.exists():
        for directory in sorted(channel_root.iterdir(), key=lambda path: path.name):
            if not directory.is_dir():
                continue
            manifest = read_manifest(directory / "emotes.json")
            if manifest is None:
                continue
            channel = str(manifest.get("channel") or directory.name).lower()
            emotes = render_emotes(
                manifest.get("emotes"), f"twitch/channels/{directory.name}"
            )
            rows = [line for line in emotes.splitlines() if line]
            channels.append(
                f"    [{lua_string(channel)}] = {{\n"
                + "\n".join(rows)
                + "\n    },"
            )

    global_emotes = render_emotes(
        global_manifest.get("emotes") if global_manifest else None, "twitch/global"
    )
    return "\n".join(
        [
            "return {",
            "    global = {",
            global_emotes,
            "    },",
            "    channels = {",
            "\n".join(channels),
            "    },",
            "}",
            "",
        ]
    )


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: generate_twitch_asset_index.py <output.lua>", file=sys.stderr)
        return 2
    output = Path(sys.argv[1])
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(build_index(), encoding="utf-8", newline="\n")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(error, file=sys.stderr)
        raise SystemExit(1)
