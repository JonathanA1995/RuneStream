#!/usr/bin/env node

const fs = require("node:fs/promises");
const path = require("node:path");

const ROOT = path.resolve(__dirname, "..");
const RESOURCE_ROOT = path.join(ROOT, "resources", "twitch");

function luaString(value) {
  return `"${value.replaceAll("\\", "\\\\").replaceAll('"', '\\"')}"`;
}

function assetFrames(emote) {
  if (Array.isArray(emote.frames) && emote.frames.length > 0) {
    return emote.frames.map((frame) => ({
      file: frame.file,
      durationMs: frame.durationMs || 100,
    }));
  }
  return emote.file ? [{ file: emote.file, durationMs: 100 }] : [];
}

async function pngDimensions(resourcePath) {
  let file;
  try {
    file = await fs.open(path.join(RESOURCE_ROOT, resourcePath.replace(/^twitch\//, "")), "r");
    const header = Buffer.alloc(24);
    const { bytesRead } = await file.read(header, 0, header.length, 0);
    if (bytesRead < header.length || header.toString("ascii", 1, 4) !== "PNG") return null;
    return { width: header.readUInt32BE(16), height: header.readUInt32BE(20) };
  } catch {
    return null;
  } finally {
    await file?.close();
  }
}

async function readManifest(file) {
  try {
    return JSON.parse(await fs.readFile(file, "utf8"));
  } catch (error) {
    if (error.code === "ENOENT") return null;
    throw error;
  }
}

async function renderEmotes(emotes, prefix) {
  const rows = await Promise.all((emotes || []).map(async (emote) => {
    const frames = assetFrames(emote)
      .filter((frame) => frame.file)
      .map(async (frame) => {
        const resourcePath = (prefix + "/" + frame.file).replaceAll("\\", "/");
        const dimensions = await pngDimensions(resourcePath);
        return "            { path = " + luaString(resourcePath)
          + ", width = " + (dimensions?.width || 30)
          + ", height = " + (dimensions?.height || 30)
          + ", durationMs = "
          + (Number(frame.durationMs) || 100) + " },";
      });
    if (frames.length === 0 || !emote.id) return "";
    return "        [" + luaString(String(emote.id)) + "] = { frames = {\n"
      + (await Promise.all(frames)).join("\n") + "\n        } },";
  }));
  return rows.filter(Boolean).join("\n");
}

async function main() {
  const outputFile = process.argv[2];
  if (!outputFile) throw new Error("Usage: generate-twitch-asset-index.js <output.lua>");

  const globalManifest = await readManifest(path.join(RESOURCE_ROOT, "global", "emotes.json"));
  const channelRoot = path.join(RESOURCE_ROOT, "channels");
  const channelNames = await fs.readdir(channelRoot).catch((error) => {
    if (error.code === "ENOENT") return [];
    throw error;
  });

  const channels = [];
  for (const directory of channelNames.sort()) {
    const manifest = await readManifest(path.join(channelRoot, directory, "emotes.json"));
    if (!manifest) continue;
    const channel = String(manifest.channel || directory).toLowerCase();
    const emotes = await renderEmotes(manifest.emotes, `twitch/channels/${directory}`);
    channels.push(`    [${luaString(channel)}] = {\n${emotes.split("\n").filter(Boolean).join("\n")}\n    },`);
  }

  const output = [
    "return {",
    "    global = {",
    await renderEmotes(globalManifest && globalManifest.emotes, "twitch/global"),
    "    },",
    "    channels = {",
    channels.join("\n"),
    "    },",
    "}",
    "",
  ].join("\n");

  await fs.mkdir(path.dirname(outputFile), { recursive: true });
  await fs.writeFile(outputFile, output);
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
