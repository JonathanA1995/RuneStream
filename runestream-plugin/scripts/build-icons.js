const fs = require("fs");
const path = require("path");
const sharp = require("sharp");

const SRC = "C:\\Users\\home\\Desktop\\StreamScape Plugin Design (1)\\design_handoff_streamers_panel\\icons";
const LOGO_SRC = "C:\\Users\\home\\Desktop\\StreamScape Plugin Design (1)\\design_handoff_streamers_panel\\logo";
const OUT = path.join(__dirname, "..", "resources");

fs.mkdirSync(OUT, { recursive: true });

function recolor(svgText, replacements) {
    let result = svgText;
    for (const [from, to] of replacements) {
        result = result.split(from).join(to);
    }
    return result;
}

const KEEP_CHUNKS = new Set(["IHDR", "PLTE", "tRNS", "IDAT", "IEND"]);

function stripAncillaryChunks(buffer) {
    const PNG_SIGNATURE_LENGTH = 8;
    const out = [buffer.subarray(0, PNG_SIGNATURE_LENGTH)];
    let pos = PNG_SIGNATURE_LENGTH;
    while (pos < buffer.length) {
        const length = buffer.readUInt32BE(pos);
        const type = buffer.toString("ascii", pos + 4, pos + 8);
        const chunkEnd = pos + 12 + length;
        if (KEEP_CHUNKS.has(type)) {
            out.push(buffer.subarray(pos, chunkEnd));
        }
        pos = chunkEnd;
    }
    return Buffer.concat(out);
}

async function render(svgText, width, height, outName) {
    const rendered = await sharp(Buffer.from(svgText))
        .resize(width, height, { fit: "fill" })
        .png()
        .toBuffer();
    fs.writeFileSync(path.join(OUT, outName), stripAncillaryChunks(rendered));
    console.log(`wrote ${outName} (${width}x${height})`);
}

async function main() {
    const twitch = fs.readFileSync(path.join(SRC, "icon-twitch.svg"), "utf8");
    const youtube = fs.readFileSync(path.join(SRC, "icon-youtube.svg"), "utf8");
    const logo = fs.readFileSync(path.join(SRC, "logo-mark-header.svg"), "utf8");

    await render(twitch, 11, 12, "twitch_list.png");
    await render(
        recolor(twitch, [["#0E0C09", "#1F1912"]]),
        11, 12, "twitch_tab_active.png"
    );
    await render(
        recolor(twitch, [["#9B6BE8", "#7A6A9A"]]),
        11, 12, "twitch_tab_inactive.png"
    );

    await render(youtube, 14, 10, "youtube_list.png");
    await render(
        recolor(youtube, [["#FFFFFF", "#1F1912"]]),
        15, 11, "youtube_tab_active.png"
    );
    await render(
        recolor(youtube, [["#E0413A", "#9A5A54"], ["#FFFFFF", "#0E0C09"]]),
        15, 11, "youtube_tab_inactive.png"
    );

    await render(logo, 13, 13, "logo_mark_header.png");
}

main().catch((err) => {
    console.error(err);
    process.exit(1);
});
