#!/usr/bin/env python3
"""Render the StreamScape SVG icons used by the RuneStream plugin."""

import argparse
import io
import struct
from pathlib import Path

import cairosvg
from PIL import Image


REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_ICON_ROOT = (
    Path.home()
    / "Desktop"
    / "StreamScape Plugin Design"
    / "design_handoff_streamers_panel"
    / "icons"
)
DEFAULT_OUTPUT = REPO_ROOT / "runestream-plugin" / "resources"
KEEP_CHUNKS = {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND"}


def recolor(svg_text: str, replacements: list[tuple[str, str]]) -> str:
    for source, target in replacements:
        svg_text = svg_text.replace(source, target)
    return svg_text


def strip_ancillary_chunks(data: bytes) -> bytes:
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("renderer did not return a PNG")
    output = [data[:8]]
    position = 8
    while position < len(data):
        if position + 8 > len(data):
            raise ValueError("truncated PNG chunk header")
        length = struct.unpack_from(">I", data, position)[0]
        end = position + 12 + length
        if end > len(data):
            raise ValueError("truncated PNG chunk")
        chunk_type = data[position + 4 : position + 8]
        if chunk_type in KEEP_CHUNKS:
            output.append(data[position:end])
        position = end
    return b"".join(output)


def render(svg_text: str, width: int, height: int, output: Path) -> None:
    png = cairosvg.svg2png(
        bytestring=svg_text.encode("utf-8"), output_width=width, output_height=height
    )
    rgba = Image.open(io.BytesIO(png)).convert("RGBA")
    rgba.save(output, format="PNG", optimize=True, compress_level=9)
    output.write_bytes(strip_ancillary_chunks(output.read_bytes()))
    print(f"wrote {output.name} ({width}x{height})")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--icons", type=Path, default=DEFAULT_ICON_ROOT)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    twitch = (args.icons / "icon-twitch.svg").read_text(encoding="utf-8")
    youtube = (args.icons / "icon-youtube.svg").read_text(encoding="utf-8")
    logo = (args.icons / "logo-mark-header.svg").read_text(encoding="utf-8")

    render(twitch, 11, 12, args.output / "twitch_list.png")
    render(
        recolor(twitch, [("#0E0C09", "#1F1912")]),
        11,
        12,
        args.output / "twitch_tab_active.png",
    )
    render(
        recolor(twitch, [("#9B6BE8", "#7A6A9A")]),
        11,
        12,
        args.output / "twitch_tab_inactive.png",
    )
    render(youtube, 14, 10, args.output / "youtube_list.png")
    render(
        recolor(youtube, [("#FFFFFF", "#1F1912")]),
        15,
        11,
        args.output / "youtube_tab_active.png",
    )
    render(
        recolor(youtube, [("#E0413A", "#9A5A54"), ("#FFFFFF", "#0E0C09")]),
        15,
        11,
        args.output / "youtube_tab_inactive.png",
    )
    render(logo, 13, 13, args.output / "logo_mark_header.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
