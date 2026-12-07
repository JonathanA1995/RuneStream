(function () {
    "use strict";

    if (window.Twitch && Twitch.Player) {
        var bg = new Twitch.Player("twitchBg", {
            video: "2951216880",
            width: "100%",
            height: "100%",
            autoplay: true,
            muted: true,
            controls: false,
            parent: ["runestream.net", "www.runestream.net", "localhost", "127.0.0.1"],
        });
        bg.addEventListener(Twitch.Player.ENDED, function () {
            bg.seek(0);
            bg.play();
        });
    }

    var STEP_MS = 4500;
    var CAPTIONS = {
        inventory: "All 28 inventory slots plus the money pouch, updated live as you play.",
        equipment: "Worn equipment in the real in-game layout, with total weight.",
        skills: "Every skill level, plus total level, combat level and quest points.",
        quests: "Completed, in progress and not started, with a progress bar.",
        bits: "Viewers spend Bits on in-game effects. You choose the price and cooldown for each.",
    };
    var CAPTION_TITLES = { inventory: "Inventory", equipment: "Gear", skills: "Skills", quests: "Quests", bits: "Bit events" };
    var REAL_LABELS = { inventory: "Inventory", equipment: "Worn equipment", skills: "Skills", quests: "Quests", bits: "Bit events" };

    var captionEl = document.querySelector(".tour-caption");
    var titleEl = document.getElementById("tourTitle");
    var descEl = document.getElementById("tourDesc");
    var stepIndex = 0;
    var stepTimer = null;

    function tabs() {
        return Array.prototype.slice.call(document.querySelectorAll("#tabBar .tab")).filter(function (btn) {
            return !btn.hidden;
        });
    }

    function showCaption(tabId) {
        titleEl.textContent = CAPTION_TITLES[tabId] || "";
        descEl.textContent = CAPTIONS[tabId] || "";
        captionEl.classList.add("visible");
    }

    function tabIdFor(btn) {
        var label = btn.querySelector(".tab-label");
        var text = label && label.textContent;
        return Object.keys(REAL_LABELS).filter(function (id) { return REAL_LABELS[id] === text; })[0];
    }

    function autoScrollFlyout() {
        var body = document.getElementById("flyoutBody");
        if (!body) return;
        body.style.scrollBehavior = "smooth";
        body.scrollTop = 0;
        var max = body.scrollHeight - body.clientHeight;
        if (max <= 4) return;
        setTimeout(function () { body.scrollTop = max; }, STEP_MS * 0.35);
    }

    function step() {
        var visible = tabs();
        if (!visible.length) return;
        stepIndex = stepIndex % visible.length;
        var btn = visible[stepIndex];
        btn.click();
        showCaption(tabIdFor(btn));
        setTimeout(autoScrollFlyout, 200);
        stepIndex++;
    }

    function ready() {
        return tabs().some(function (btn) { return !btn.disabled; });
    }

    var waitTimer = setInterval(function () {
        if (!ready()) return;
        clearInterval(waitTimer);
        step();
        stepTimer = setInterval(step, STEP_MS);
    }, 150);
})();
