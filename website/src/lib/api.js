// The relay lives on its own subdomain, not this site's origin, so every call needs an
// absolute URL - a plain "/api/..." fetch would hit this site's own (non-existent) backend.
export const EBS_BASE = "https://api.runestream.net";

export const DEMO = false;

export const DEMO_CHANNELS = [
    { name: "ashveil", platform: "twitch", status: "added" },
    { name: "ironbramble", platform: "twitch", status: "added" },
    { name: "@kerrigan_rs", platform: "youtube", status: "added" },
    { name: "mossgiant88", platform: "twitch", status: "added" },
    { name: "tickmanip", platform: "twitch", status: "added" },
    { name: "@zarosfan", platform: "youtube", status: "added" },
    { name: "deadeye_dan", platform: "twitch", status: "added" },
    { name: "slayerjen", platform: "twitch", status: "added" },
];

export function normalise(name, platform) {
    name = name.trim().toLowerCase();
    if (platform === "youtube" && name && name.charAt(0) !== "@") name = "@" + name;
    if (platform === "twitch") name = name.replace(/^@/, "");
    return name;
}

export function fetchMe() {
    if (DEMO) {
        try {
            return Promise.resolve(JSON.parse(sessionStorage.getItem("rs-demo-user")));
        } catch {
            return Promise.resolve(null);
        }
    }
    return fetch(EBS_BASE + "/api/me", { credentials: "include" })
        .then((r) => (r.ok ? r.json() : null))
        .catch(() => null);
}

export function fetchEmoteChannels() {
    if (DEMO) return Promise.resolve(DEMO_CHANNELS.slice());
    return fetch(EBS_BASE + "/api/emote-channels").then((r) => {
        if (!r.ok) throw new Error(String(r.status));
        return r.json();
    });
}

function demoRequest(channels, platform, name) {
    return new Promise((resolve) => {
        setTimeout(() => {
            const hit = channels.find((c) => c.platform === platform && c.name === name);
            if (hit) resolve({ result: hit.status === "requested" ? "already_requested" : "already_added", name });
            else if (name.replace("@", "").length < 4) resolve({ result: "not_found", name });
            else resolve({ result: "requested", name });
        }, 1200);
    });
}

export function postEmoteRequest(channels, platform, name) {
    if (DEMO) return demoRequest(channels, platform, name);
    return fetch(EBS_BASE + "/api/emote-requests", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ platform, name }),
    }).then((r) => {
        if (!r.ok) throw new Error(String(r.status));
        return r.json();
    });
}
