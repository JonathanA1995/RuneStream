#!/usr/bin/env python3
"""Download, resize, and bundle Twitch channel and global chat assets."""

import argparse
import io
import json
import os
import re
import shutil
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

from PIL import Image


REPO_ROOT = Path(__file__).resolve().parents[3]
PLUGIN_ROOT = REPO_ROOT / "runestream-plugin"
CHANNELS_FILE = REPO_ROOT / "verified-channels.json"
RESOURCE_ROOT = PLUGIN_ROOT / "resources" / "twitch"
RELAY_ENV_FILE = REPO_ROOT / "runestream-relay" / ".env"
MAX_EMOTE_FRAMES = 48
AVATAR_SIZE = 32
EMOTE_SIZE = 20
BADGE_SIZE = 16
AVATAR_COLORS = 128
EMOTE_COLORS = 128
BADGE_COLORS = 64
TIMEOUT_SECONDS = 45
KEEP_PNG_CHUNKS = {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND"}
UI_ICON_FILES = {
    "ribbon.png",
}


def load_relay_env() -> None:
    try:
        lines = RELAY_ENV_FILE.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        return
    for line in lines:
        match = re.match(r"^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$", line)
        if not match or os.environ.get(match.group(1)):
            continue
        value = match.group(2)
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        else:
            value = re.sub(r"\s+#.*$", "", value)
        os.environ[match.group(1)] = value


def required_env(name: str) -> str:
    value = os.environ.get(name)
    if not value:
        raise RuntimeError(f"Missing required environment variable {name}")
    return value


def request_bytes(url: str, headers: dict[str, str] | None = None, data: bytes | None = None) -> bytes:
    request = urllib.request.Request(url, data=data, headers=headers or {})
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
            return response.read()
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"Request failed ({error.code}) for {url}") from error
    except urllib.error.URLError as error:
        raise RuntimeError(f"Request failed for {url}: {error.reason}") from error


def request_json(url: str, headers: dict[str, str] | None = None, data: bytes | None = None) -> dict[str, Any]:
    return json.loads(request_bytes(url, headers, data).decode("utf-8"))


def post_app_token(client_id: str, client_secret: str) -> str:
    body = urllib.parse.urlencode(
        {
            "client_id": client_id,
            "client_secret": client_secret,
            "grant_type": "client_credentials",
        }
    ).encode("ascii")
    payload = request_json(
        "https://id.twitch.tv/oauth2/token",
        {"Content-Type": "application/x-www-form-urlencoded"},
        body,
    )
    return payload["access_token"]


def helix_headers(client_id: str, token: str) -> dict[str, str]:
    return {"Client-Id": client_id, "Authorization": f"Bearer {token}"}


def helix_json(path: str, headers: dict[str, str], params: dict[str, str] | None = None) -> dict[str, Any]:
    url = "https://api.twitch.tv/helix/" + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    return request_json(url, headers)


def get_channel(login: str, headers: dict[str, str]) -> dict[str, Any]:
    result = helix_json("users", headers, {"login": login})
    entries = result.get("data") or []
    if not entries:
        raise RuntimeError(f"Twitch channel not found: {login}")
    return entries[0]


def get_channel_emotes(user_id: str, headers: dict[str, str]) -> list[dict[str, Any]]:
    return helix_json("chat/emotes", headers, {"broadcaster_id": user_id}).get("data") or []


def get_global_emotes(headers: dict[str, str]) -> list[dict[str, Any]]:
    return helix_json("chat/emotes/global", headers).get("data") or []


def get_badges(path: str, headers: dict[str, str], params: dict[str, str] | None = None) -> list[dict[str, Any]]:
    return helix_json(path, headers, params).get("data") or []


def safe_name(value: Any) -> str:
    result = re.sub(r"[^a-z0-9_]+", "_", str(value).lower()).strip("_")
    return result or "emote"


def strip_ancillary_png_chunks(data: bytes) -> bytes:
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("image encoder did not produce a PNG")
    chunks = [data[:8]]
    position = 8
    while position < len(data):
        if position + 8 > len(data):
            raise ValueError("truncated PNG chunk header")
        length = int.from_bytes(data[position : position + 4], "big")
        end = position + 12 + length
        if end > len(data):
            raise ValueError("truncated PNG chunk")
        if data[position + 4 : position + 8] in KEEP_PNG_CHUNKS:
            chunks.append(data[position:end])
        position = end
    return b"".join(chunks)


def save_png_icon(
    image: Image.Image,
    output_path: Path,
    max_size: int,
    colors: int,
) -> None:
    output_path.parent.mkdir(parents=True, exist_ok=True)
    rgba = image.convert("RGBA")
    scale = max_size / max(rgba.width, rgba.height)
    dimensions = (
        max(1, round(rgba.width * scale)),
        max(1, round(rgba.height * scale)),
    )
    if rgba.size != dimensions:
        rgba = rgba.resize(dimensions, Image.Resampling.LANCZOS)
    palette = rgba.quantize(
        colors=colors,
        method=Image.Quantize.FASTOCTREE,
        dither=Image.Dither.NONE,
    )
    buffer = io.BytesIO()
    palette.save(buffer, format="PNG", optimize=True, compress_level=9)
    optimized = strip_ancillary_png_chunks(buffer.getvalue())
    temporary = output_path.with_name(f"{output_path.name}.tmp-{os.getpid()}")
    temporary.write_bytes(optimized)
    temporary.replace(output_path)


def emote_source(emote: dict[str, Any]) -> bytes:
    formats = emote.get("format") or []
    image_format = "animated" if "animated" in formats else "static"
    url = (
        "https://static-cdn.jtvnw.net/emoticons/v2/"
        + urllib.parse.quote(str(emote["id"]), safe="")
        + f"/{image_format}/dark/2.0"
    )
    return request_bytes(url)


def save_emote(emote: dict[str, Any], output_dir: Path) -> dict[str, Any]:
    source = emote_source(emote)
    base = f"{safe_name(emote.get('name', 'emote'))}_{safe_name(emote.get('id', ''))}"
    with Image.open(io.BytesIO(source)) as image:
        frame_count = getattr(image, "n_frames", 1)
        if frame_count < 2:
            filename = f"{base}.png"
            save_png_icon(image, output_dir / "emotes" / filename, EMOTE_SIZE, EMOTE_COLORS)
            return {"name": emote.get("name"), "id": emote.get("id"), "animated": False, "file": f"emotes/{filename}"}

        selected_count = min(frame_count, MAX_EMOTE_FRAMES)
        frame_dir_name = base
        frame_dir = output_dir / "emotes" / frame_dir_name
        frame_dir.mkdir(parents=True, exist_ok=True)
        frames = []
        for index in range(selected_count):
            image.seek(index)
            duration = image.info.get("duration", 100) or 100
            filename = f"frame_{index + 1:03d}.png"
            save_png_icon(image.copy(), frame_dir / filename, EMOTE_SIZE, EMOTE_COLORS)
            frames.append(
                {"file": f"emotes/{frame_dir_name}/{filename}", "durationMs": duration}
            )
        return {
            "name": emote.get("name"),
            "id": emote.get("id"),
            "animated": True,
            "truncated": selected_count < frame_count,
            "frames": frames,
        }


def save_badges(badge_sets: list[dict[str, Any]], output_dir: Path) -> list[dict[str, Any]]:
    manifest = []
    for badge_set in badge_sets:
        set_dir = safe_name(badge_set.get("set_id", ""))
        for version in badge_set.get("versions") or []:
            file = f"{set_dir}/{safe_name(version.get('id', ''))}.png"
            image_url = version.get("image_url_4x") or version.get("image_url_2x") or version.get("image_url_1x")
            if not image_url:
                continue
            with Image.open(io.BytesIO(request_bytes(image_url))) as image:
                save_png_icon(
                    image,
                    output_dir / set_dir / f"{safe_name(version.get('id', ''))}.png",
                    BADGE_SIZE,
                    BADGE_COLORS,
                )
            manifest.append(
                {
                    "setId": badge_set.get("set_id"),
                    "id": version.get("id"),
                    "title": version.get("title"),
                    "description": version.get("description"),
                    "file": f"badges/{file}",
                }
            )
    return manifest


def replace_directory(temp_dir: Path, output_dir: Path) -> None:
    if output_dir.exists():
        shutil.rmtree(output_dir)
    output_dir.parent.mkdir(parents=True, exist_ok=True)
    temp_dir.replace(output_dir)


def write_json(path: Path, value: Any) -> None:
    path.write_text(json.dumps(value, separators=(",", ":")) + "\n", encoding="utf-8")


def sync_channel(login: str, headers: dict[str, str]) -> None:
    channel = get_channel(login, headers)
    emotes = get_channel_emotes(str(channel["id"]), headers)
    badges = get_badges(
        "chat/badges",
        headers,
        {"broadcaster_id": str(channel["id"])},
    )
    output_dir = RESOURCE_ROOT / "channels" / login
    temp_dir = output_dir.with_name(f"{output_dir.name}.tmp-{os.getpid()}")
    if temp_dir.exists():
        shutil.rmtree(temp_dir)
    (temp_dir / "emotes").mkdir(parents=True)
    (temp_dir / "badges").mkdir(parents=True)
    try:
        with Image.open(io.BytesIO(request_bytes(channel["profile_image_url"]))) as avatar:
            save_png_icon(avatar, temp_dir / "avatar.png", AVATAR_SIZE, AVATAR_COLORS)
        emote_manifest = [save_emote(emote, temp_dir) for emote in emotes]
        write_json(
            temp_dir / "emotes.json",
            {"channel": login, "channelId": channel["id"], "emotes": emote_manifest},
        )
        badge_manifest = save_badges(badges, temp_dir / "badges")
        write_json(
            temp_dir / "badges.json",
            {"channel": login, "channelId": channel["id"], "badges": badge_manifest},
        )
        replace_directory(temp_dir, output_dir)
        print(f"{login}: avatar, {len(emote_manifest)} emotes, {len(badge_manifest)} badges")
    except Exception:
        if temp_dir.exists():
            shutil.rmtree(temp_dir)
        raise


def sync_global_assets(headers: dict[str, str]) -> None:
    emotes = get_global_emotes(headers)
    badges = get_badges("chat/badges/global", headers)
    output_dir = RESOURCE_ROOT / "global"
    temp_dir = output_dir.with_name(f"{output_dir.name}.tmp-{os.getpid()}")
    if temp_dir.exists():
        shutil.rmtree(temp_dir)
    (temp_dir / "emotes").mkdir(parents=True)
    (temp_dir / "badges").mkdir(parents=True)
    try:
        emote_manifest = [save_emote(emote, temp_dir) for emote in emotes]
        write_json(temp_dir / "emotes.json", {"emotes": emote_manifest})
        badge_manifest = save_badges(badges, temp_dir / "badges")
        write_json(temp_dir / "badges.json", {"badges": badge_manifest})
        replace_directory(temp_dir, output_dir)
        print(f"Twitch global: {len(emote_manifest)} emotes, {len(badge_manifest)} badges")
    except Exception:
        if temp_dir.exists():
            shutil.rmtree(temp_dir)
        raise


def optimize_existing_assets() -> None:
    if not RESOURCE_ROOT.exists():
        raise FileNotFoundError(f"Twitch resources directory not found: {RESOURCE_ROOT}")
    assets = []
    for path in RESOURCE_ROOT.rglob("*.png"):
        relative = path.relative_to(RESOURCE_ROOT)
        if any(".tmp-" in part for part in relative.parts):
            continue
        if relative.name == "avatar.png":
            settings = (AVATAR_SIZE, AVATAR_COLORS)
        elif "badges" in relative.parts:
            settings = (BADGE_SIZE, BADGE_COLORS)
        elif "emotes" in relative.parts:
            settings = (EMOTE_SIZE, EMOTE_COLORS)
        else:
            continue
        assets.append((path, *settings))

    for name in UI_ICON_FILES:
        path = PLUGIN_ROOT / "resources" / name
        if not path.is_file():
            continue
        with Image.open(path) as source:
            max_size = max(source.width, source.height)
        assets.append((path, max_size, 64))

    before = sum(path.stat().st_size for path, _, _ in assets)
    for path, max_size, colors in assets:
        with Image.open(path) as source:
            image = source.copy()
        save_png_icon(image, path, max_size, colors)
    after = sum(path.stat().st_size for path, _, _ in assets)
    saved = before - after
    percent = (saved / before * 100) if before else 0
    print(
        f"Optimized {len(assets)} assets: {before:,} -> {after:,} bytes "
        f"({saved:,} bytes, {percent:.1f}% smaller)"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--optimize-existing",
        action="store_true",
        help="resize and recompress bundled Twitch PNGs without downloading",
    )
    args = parser.parse_args()
    if args.optimize_existing:
        optimize_existing_assets()
        return 0

    load_relay_env()
    catalog = json.loads(CHANNELS_FILE.read_text(encoding="utf-8"))
    channels = catalog.get("twitch") if isinstance(catalog, dict) else None
    if not isinstance(channels, list) or any(
        not isinstance(name, str) or not re.fullmatch(r"[a-z0-9_]{1,25}", name, re.IGNORECASE)
        for name in channels
    ):
        raise ValueError(
            f"{CHANNELS_FILE.relative_to(REPO_ROOT)} must contain a 'twitch' array of channel logins"
        )
    client_id = required_env("TWITCH_CLIENT_ID")
    client_secret = required_env("TWITCH_CLIENT_SECRET")
    token = post_app_token(client_id, client_secret)
    headers = helix_headers(client_id, token)
    sync_global_assets(headers)
    for login in dict.fromkeys(name.lower() for name in channels):
        sync_channel(login, headers)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(str(error), file=sys.stderr)
        raise SystemExit(1)
