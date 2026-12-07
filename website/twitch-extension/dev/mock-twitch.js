(function () {
    "use strict";

    var CONFIG_KEY = "runestream-dev-config";
    var lastSku = null;
    var listeners = { config: [], features: [], complete: [], cancelled: [] };

    function b64url(bytes) {
        var bin = "";
        bytes.forEach(function (b) { bin += String.fromCharCode(b); });
        return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    }

    function signDevJwt(secretB64, payload) {
        var enc = new TextEncoder();
        var head = b64url(enc.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
        var body = b64url(enc.encode(JSON.stringify(payload)));
        var raw = Uint8Array.from(atob(secretB64), function (c) { return c.charCodeAt(0); });
        return crypto.subtle.importKey("raw", raw, { name: "HMAC", hash: "SHA-256" }, false, ["sign"])
            .then(function (key) { return crypto.subtle.sign("HMAC", key, enc.encode(head + "." + body)); })
            .then(function (sig) { return head + "." + body + "." + b64url(new Uint8Array(sig)); });
    }

    function readConfig() {
        try { return JSON.parse(localStorage.getItem(CONFIG_KEY)); } catch (e) { return null; }
    }

    var role = window.RUNESTREAM_DEV_ROLE || "viewer";
    var channelId = window.CHANNEL_ID || "0";

    var ext = {
        onAuthorized: function (cb) {
            var payload = { channel_id: channelId, role: role, opaque_user_id: "U-dev", user_id: "dev", exp: Math.floor(Date.now() / 1000) + 3600 };
            var done = function (token) { cb({ token: token, channelId: channelId, clientId: "dev", userId: "U-dev" }); };
            if (window.DEV_EXTENSION_SECRET) {
                signDevJwt(window.DEV_EXTENSION_SECRET, payload).then(done);
            } else {
                setTimeout(function () { done("dev"); }, 0);
            }
        },
        configuration: {
            broadcaster: readConfig(),
            onChanged: function (cb) {
                listeners.config.push(cb);
                setTimeout(cb, 0);
            },
            set: function (segment, version, content) {
                var seg = { version: version, content: content };
                localStorage.setItem(CONFIG_KEY, JSON.stringify(seg));
                ext.configuration.broadcaster = seg;
            },
        },
        features: {
            isBitsEnabled: true,
            onChanged: function (cb) { listeners.features.push(cb); },
        },
        bits: {
            getProducts: function () {
                var S = window.RuneStreamSettings;
                var products = [];
                S.BIT_EFFECTS.forEach(function (e) {
                    S.BIT_PRICES.forEach(function (p) {
                        products.push({ sku: S.skuFor(e.id, p), displayName: e.name, cost: { amount: p, type: "bits" } });
                    });
                });
                return Promise.resolve(products);
            },
            useBits: function (sku) {
                lastSku = sku;
                setTimeout(function () {
                    if (window.confirm("[Dev] Spend Bits on " + sku + "?")) {
                        listeners.complete.forEach(function (cb) {
                            cb({ initiator: "current_user", displayName: "DevUser", product: { sku: sku }, transactionReceipt: "dev-receipt" });
                        });
                    } else {
                        listeners.cancelled.forEach(function (cb) { cb(); });
                    }
                }, 50);
            },
            onTransactionComplete: function (cb) { listeners.complete.push(cb); },
            onTransactionCancelled: function (cb) { listeners.cancelled.push(cb); },
        },
    };

    window.addEventListener("storage", function (e) {
        if (e.key === CONFIG_KEY) {
            ext.configuration.broadcaster = readConfig();
            listeners.config.forEach(function (cb) { cb(); });
        }
    });

    window.Twitch = window.Twitch || {};
    window.Twitch.ext = ext;

    if (!window.RUNESTREAM_DEV_MOCK_API) {
        return;
    }
    var realFetch = window.fetch.bind(window);
    var cooldowns = {};
    var lv = [99, 99, 99, 99, 99, 99, 99, 92, 88, 99, 85, 90, 82, 80, 84, 99, 78, 75, 99, 86, 77, 83, 72, 99, 99, 90, 108, 95, 99];
    var LOADOUT = {
        weight_kg: 4.2,
        money_pouch: 1284563210,
        equipment: [[0, 1], [17, 12], [1, 2], [2, 3], [13, 10, 1640], [3, 4], [4, 5], [7, 6], [9, 7], [10, 8]].map(function (a) { return { slot: a[0], item_id: a[1], count: a[2] || 1 }; }),
        inventory: [[0, 20, 1], [1, 20, 1], [2, 21, 1], [4, 22, 48750000], [5, 23, 1], [6, 23, 1], [9, 10, 2500]].map(function (a) { return { slot: a[0], item_id: a[1], count: a[2] }; }),
        skills: lv.map(function (l, i) { return { skill_id: i, level: l }; }),
        combat_level: 138,
        quest_points: 315,
        quests: Array.from({ length: 300 }, function (_, i) { return { finished: i < 241, started: i >= 241 && i < 252 }; }),
    };
    function json(body, status) {
        return Promise.resolve(new Response(JSON.stringify(body), { status: status || 200, headers: { "Content-Type": "application/json" } }));
    }
    window.fetch = function (url, opts) {
        var u = String(url);
        if (u.indexOf("/ext/loadout") !== -1) { return json(LOADOUT); }
        if (u.indexOf("/item-name") !== -1) { return json({ name: null }); }
        if (u.indexOf("/ext/bits/status") !== -1) { return json({ paused: false, cooldowns: cooldowns }); }
        if (u.indexOf("/ext/bits/redeem") !== -1) {
            var conf = window.RuneStreamSettings.parse(readConfig() && readConfig().content);
            var cut = lastSku ? lastSku.lastIndexOf("_") : -1;
            var id = cut > 0 ? lastSku.slice(0, cut) : null;
            if (id && conf.bits.rewards[id]) {
                cooldowns[id] = Date.now() + conf.bits.rewards[id].cooldown * 1000;
            }
            return json({ ok: true, cooldowns: cooldowns });
        }
        if (u.indexOf("/ext/broadcaster/connection") !== -1) {
            return json({ connected: true, lastSeenSeconds: 4, characterName: "Ashveil" });
        }
        if (u.indexOf("/ext/broadcaster/settings") !== -1) { return json({ ok: true }); }
        return realFetch(url, opts);
    };
})();
