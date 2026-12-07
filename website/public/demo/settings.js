(function () {
    "use strict";

    var SETTINGS_VERSION = "1";

    var BIT_EFFECTS = [
        { id: "death", name: "Death sound", desc: "Plays the death sound in the streamer's game.", done: "Playing the death sound." },
        { id: "blackout", name: "Blackout", desc: "Fades the streamer's game view to black for 5 seconds.", done: "Screen fades to black for 5 seconds." },
        { id: "tint", name: "Mystery tint", desc: "Fades a random colour over the streamer's game view for 4 seconds.", done: "Screen gets a mystery tint for 4 seconds." },
        { id: "vignette", name: "Low health warning", desc: "Flashes a pulsing red border around the streamer's game view for 3 seconds.", done: "Low health warning flashes for 3 seconds." },
        { id: "hide_minimap", name: "Hide minimap", desc: "Hides the streamer's minimap for 8 seconds.", done: "Minimap hidden for 8 seconds." },
        { id: "hide_inventory", name: "Hide inventory", desc: "Hides the streamer's inventory for 8 seconds.", done: "Inventory hidden for 8 seconds." },
        { id: "hide_action_bar", name: "Hide action bar", desc: "Hides the streamer's action bar for 8 seconds.", done: "Action bar hidden for 8 seconds." },
        { id: "fake_low_hp", name: "Fake low HP", desc: "Makes the streamer's health display show 1 HP for 3 seconds (doesn't actually hurt them).", done: "Health display faked to 1 for 3 seconds." },
    ];
    var BIT_PRICES = [10, 25, 50, 100, 150, 200, 250, 500, 1000];
    var BIT_COOLDOWNS = [15, 30, 60, 120, 300];

    var ALERTS = [
        { id: "follow", name: "New follower", desc: "Someone follows the channel.", tags: ["{name}"], sample: { name: "mossgiant88" } },
        { id: "sub", name: "New subscriber", desc: "Someone subscribes for the first time.", tags: ["{name}", "{tier}"], sample: { name: "IronBramble", tier: "Tier 1" } },
        { id: "resub", name: "Resubscriber", desc: "Someone shares a resub message.", tags: ["{name}", "{months}", "{streak}", "{tier}"], sample: { name: "Kerrigan_rs", months: "14", streak: "6", tier: "Tier 1" } },
        { id: "gift", name: "Gifted subs", desc: "Someone gifts subs to chat.", tags: ["{name}", "{count}"], sample: { name: "Zaros_fan", count: "5" } },
        { id: "raid", name: "Raid", desc: "Another streamer raids your channel.", tags: ["{name}", "{viewers}"], sample: { name: "tickmanip", viewers: "87" } },
        { id: "cheer", name: "Cheer", desc: "Someone cheers Bits in chat.", tags: ["{name}", "{bits}"], sample: { name: "deadeye_dan", bits: "500" } },
    ];
    var ALERT_MAX_LENGTH = 80;
    var ALERT_DURATIONS = [3, 5, 6, 8, 10];
    var OVERHEAD_COLOURS = [
        { value: "#FFFF00", label: "Yellow (default)" },
        { value: "#00FFFF", label: "Cyan" },
        { value: "#FF4040", label: "Red" },
        { value: "#40FF40", label: "Green" },
        { value: "#FFFFFF", label: "White" },
    ];

    function defaults() {
        return {
            panels: { inventory: true, equipment: true, skills: true, quests: true, bits: true },
            moneyPouch: true,
            bits: {
                paused: false,
                rewards: {
                    death: { on: true, price: 200, cooldown: 60 },
                    blackout: { on: true, price: 500, cooldown: 120 },
                    tint: { on: true, price: 150, cooldown: 60 },
                    vignette: { on: true, price: 250, cooldown: 90 },
                    hide_minimap: { on: false, price: 300, cooldown: 120 },
                    hide_inventory: { on: false, price: 300, cooldown: 120 },
                    hide_action_bar: { on: false, price: 300, cooldown: 120 },
                    fake_low_hp: { on: true, price: 150, cooldown: 60 },
                },
            },
            alerts: {
                colour: "#FFFF00",
                follow: { on: false, text: "Welcome {name}!", duration: 5 },
                sub: { on: true, text: "Thanks for subbing, {name}!", duration: 5 },
                resub: { on: true, text: "{name} has been here {months} months! ({streak} in a row)", duration: 6 },
                gift: { on: true, text: "{name} just gifted {count} subs!", duration: 6 },
                raid: { on: true, text: "Thanks {name} for the raid! Welcome, {viewers} raiders!", duration: 8 },
                cheer: { on: false, text: "{name} cheered {bits} Bits!", duration: 5 },
            },
        };
    }

    function merge(base, saved) {
        if (!saved || typeof saved !== "object") {
            return base;
        }
        Object.keys(base).forEach(function (key) {
            if (!(key in saved)) {
                return;
            }
            var b = base[key];
            var s = saved[key];
            if (b && typeof b === "object" && !Array.isArray(b)) {
                base[key] = merge(b, s);
            } else if (typeof s === typeof b) {
                base[key] = s;
            }
        });
        return base;
    }

    function parse(content) {
        var saved = null;
        try {
            saved = content ? JSON.parse(content) : null;
        } catch (e) {
            saved = null;
        }
        return merge(defaults(), saved);
    }

    function skuFor(effectId, price) {
        return effectId + "_" + price;
    }

    function fillTemplate(text, values) {
        return text.replace(/\{(\w+)\}/g, function (match, key) {
            return values[key] !== undefined ? values[key] : match;
        });
    }

    window.RuneStreamSettings = {
        VERSION: SETTINGS_VERSION,
        BIT_EFFECTS: BIT_EFFECTS,
        BIT_PRICES: BIT_PRICES,
        BIT_COOLDOWNS: BIT_COOLDOWNS,
        ALERTS: ALERTS,
        ALERT_MAX_LENGTH: ALERT_MAX_LENGTH,
        ALERT_DURATIONS: ALERT_DURATIONS,
        OVERHEAD_COLOURS: OVERHEAD_COLOURS,
        defaults: defaults,
        parse: parse,
        skuFor: skuFor,
        fillTemplate: fillTemplate,
    };
})();
