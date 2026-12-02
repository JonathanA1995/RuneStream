#!/usr/bin/env node

const fs = require("node:fs/promises");
const path = require("node:path");
const sharp = require("sharp");

const ROOT = path.resolve(__dirname, "..");
const CHANNELS_FILE = path.join(ROOT, "channels", "twitch-channels.json");
const OUTPUT_ROOT = path.join(ROOT, "resources", "twitch", "channels");
const RELAY_ENV_FILE = path.resolve(ROOT, "..", "runestream-relay", ".env");
const MAX_EMOTE_FRAMES = 48;
const IMAGE_SIZE = 30;
const PNG_OPTIONS = { compressionLevel: 9, palette: true, quality: 90, effort: 10 };

function resizeToIcon(image, outputPath) {
  return image
    .resize({ width: IMAGE_SIZE, height: IMAGE_SIZE, fit: "inside", withoutEnlargement: true })
    .png(PNG_OPTIONS)
    .toFile(outputPath);
}

async function loadRelayEnv() {
  let contents;
  try {
    contents = await fs.readFile(RELAY_ENV_FILE, "utf8");
  } catch (error) {
    if (error.code === "ENOENT") return;
    throw error;
  }
  for (const line of contents.split(/\r?\n/)) {
    const match = line.match(/^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/);
    if (!match || process.env[match[1]]) continue;
    let value = match[2];
    if ((value.startsWith("\"") && value.endsWith("\"")) || (value.startsWith("'") && value.endsWith("'"))) {
      value = value.slice(1, -1);
    } else {
      value = value.replace(/\s+#.*$/, "");
    }
    process.env[match[1]] = value;
  }
}

function requiredEnv(name) {
  const value = process.env[name];
  if (!value) throw new Error(`Missing required environment variable ${name}`);
  return value;
}

async function requestJson(url, headers = {}) {
  const response = await fetch(url, { headers });
  if (!response.ok) {
    throw new Error(`Request failed (${response.status}) for ${url}`);
  }
  return response.json();
}

async function postAppToken(clientId, clientSecret) {
  const response = await fetch("https://id.twitch.tv/oauth2/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: clientId,
      client_secret: clientSecret,
      grant_type: "client_credentials",
    }),
  });
  if (!response.ok) throw new Error(`Twitch token request failed (${response.status})`);
  return (await response.json()).access_token;
}

function helixHeaders(clientId, token) {
  return { "Client-Id": clientId, Authorization: `Bearer ${token}` };
}

async function getChannel(login, headers) {
  const url = new URL("https://api.twitch.tv/helix/users");
  url.searchParams.set("login", login);
  const data = await requestJson(url, headers);
  if (!data.data || data.data.length === 0) throw new Error(`Twitch channel not found: ${login}`);
  return data.data[0];
}

async function getChannelEmotes(userId, headers) {
  const url = new URL("https://api.twitch.tv/helix/chat/emotes");
  url.searchParams.set("broadcaster_id", userId);
  const data = await requestJson(url, headers);
  return data.data || [];
}

async function getGlobalEmotes(headers) {
  const data = await requestJson("https://api.twitch.tv/helix/chat/emotes/global", headers);
  return data.data || [];
}

async function getBadges(url, headers) {
  const data = await requestJson(url, headers);
  return data.data || [];
}

async function download(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`Asset download failed (${response.status}): ${url}`);
  return Buffer.from(await response.arrayBuffer());
}

function safeName(value) {
  return value.toLowerCase().replace(/[^a-z0-9_]+/g, "_").replace(/^_+|_+$/g, "") || "emote";
}

async function saveEmote(emote, outputDir) {
  const animated = (emote.format || []).includes("animated");
  const format = animated ? "animated" : "static";
  const url = `https://static-cdn.jtvnw.net/emoticons/v2/${encodeURIComponent(emote.id)}/${format}/dark/2.0`;
  const input = await download(url);
  const metadata = await sharp(input, { animated }).metadata();
  const base = `${safeName(emote.name)}_${safeName(emote.id)}`;

  if (!animated || (metadata.pages || 1) < 2) {
    const file = `${base}.png`;
    await resizeToIcon(sharp(input, { animated: false }), path.join(outputDir, "emotes", file));
    return { name: emote.name, id: emote.id, animated: false, file: `emotes/${file}` };
  }

  const frameCount = Math.min(metadata.pages, MAX_EMOTE_FRAMES);
  const frameDirName = base;
  const frameDir = path.join(outputDir, "emotes", frameDirName);
  await fs.mkdir(frameDir, { recursive: true });
  const delays = metadata.delay || [];
  const frames = [];
  for (let i = 0; i < frameCount; i += 1) {
    const file = `frame_${String(i + 1).padStart(3, "0")}.png`;
    await resizeToIcon(sharp(input, { page: i }), path.join(frameDir, file));
    frames.push({ file: `emotes/${frameDirName}/${file}`, durationMs: delays[i] || 100 });
  }
  return { name: emote.name, id: emote.id, animated: true, truncated: frameCount < metadata.pages, frames };
}

async function saveBadges(badgeSets, outputDir) {
  const manifest = [];
  for (const set of badgeSets) {
    const setDir = safeName(set.set_id);
    for (const version of set.versions || []) {
      const file = `${setDir}/${safeName(version.id)}.png`;
      const image = await download(version.image_url_4x || version.image_url_2x || version.image_url_1x);
      await fs.mkdir(path.join(outputDir, setDir), { recursive: true });
      await resizeToIcon(sharp(image), path.join(outputDir, file));
      manifest.push({
        setId: set.set_id,
        id: version.id,
        title: version.title,
        description: version.description,
        file: `badges/${file}`,
      });
    }
  }
  return manifest;
}

async function installDirectory(tempDir, outputDir) {
  await fs.rm(outputDir, { recursive: true, force: true });
  await fs.mkdir(path.dirname(outputDir), { recursive: true });
  await fs.cp(tempDir, outputDir, { recursive: true });
  await fs.rm(tempDir, { recursive: true, force: true });
}

async function syncChannel(login, headers) {
  const channel = await getChannel(login, headers);
  const emotes = await getChannelEmotes(channel.id, headers);
  const badges = await getBadges(`https://api.twitch.tv/helix/chat/badges?broadcaster_id=${encodeURIComponent(channel.id)}`, headers);
  const avatar = await download(channel.profile_image_url);
  const outputDir = path.join(OUTPUT_ROOT, login);
  const tempDir = `${outputDir}.tmp-${process.pid}`;
  await fs.rm(tempDir, { recursive: true, force: true });
  await fs.mkdir(path.join(tempDir, "emotes"), { recursive: true });
  await fs.mkdir(path.join(tempDir, "badges"), { recursive: true });
  try {
    await resizeToIcon(sharp(avatar), path.join(tempDir, "avatar.png"));
    const manifest = [];
    for (const emote of emotes) manifest.push(await saveEmote(emote, tempDir));
    await fs.writeFile(path.join(tempDir, "emotes.json"), `${JSON.stringify({ channel: login, channelId: channel.id, emotes: manifest })}\n`);
    const badgeManifest = await saveBadges(badges, path.join(tempDir, "badges"));
    await fs.writeFile(path.join(tempDir, "badges.json"), `${JSON.stringify({ channel: login, channelId: channel.id, badges: badgeManifest })}\n`);
    await installDirectory(tempDir, outputDir);
    console.log(`${login}: avatar, ${manifest.length} emotes, ${badgeManifest.length} badges`);
  } catch (error) {
    await fs.rm(tempDir, { recursive: true, force: true });
    throw error;
  }
}

async function syncGlobalAssets(headers) {
  const emotes = await getGlobalEmotes(headers);
  const badges = await getBadges("https://api.twitch.tv/helix/chat/badges/global", headers);
  const globalDir = path.join(ROOT, "resources", "twitch", "global");
  const tempDir = `${globalDir}.tmp-${process.pid}`;
  await fs.rm(tempDir, { recursive: true, force: true });
  await fs.mkdir(path.join(tempDir, "emotes"), { recursive: true });
  await fs.mkdir(path.join(tempDir, "badges"), { recursive: true });
  try {
    const emoteManifest = [];
    for (const emote of emotes) emoteManifest.push(await saveEmote(emote, tempDir));
    await fs.writeFile(path.join(tempDir, "emotes.json"), `${JSON.stringify({ emotes: emoteManifest })}\n`);
    const badgeManifest = await saveBadges(badges, path.join(tempDir, "badges"));
    await fs.writeFile(path.join(tempDir, "badges.json"), `${JSON.stringify({ badges: badgeManifest })}\n`);
    await installDirectory(tempDir, globalDir);
    console.log(`Twitch global: ${emoteManifest.length} emotes, ${badgeManifest.length} badges`);
  } catch (error) {
    await fs.rm(tempDir, { recursive: true, force: true });
    throw error;
  }
}

async function main() {
  await loadRelayEnv();
  const raw = await fs.readFile(CHANNELS_FILE, "utf8");
  const channels = JSON.parse(raw);
  if (!Array.isArray(channels) || channels.some((name) => typeof name !== "string" || !/^[a-z0-9_]{1,25}$/i.test(name))) {
    throw new Error(`${path.relative(ROOT, CHANNELS_FILE)} must be a JSON array of Twitch channel logins`);
  }
  const clientId = requiredEnv("TWITCH_CLIENT_ID");
  const clientSecret = requiredEnv("TWITCH_CLIENT_SECRET");
  const token = await postAppToken(clientId, clientSecret);
  const headers = helixHeaders(clientId, token);
  await syncGlobalAssets(headers);
  for (const login of [...new Set(channels.map((name) => name.toLowerCase()))]) {
    await syncChannel(login, headers);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
