(function () {
    "use strict";

    var EVENT_KINDS = [
        { kind: "follow", label: "New follower" },
        { kind: "subscribe", label: "New subscriber" },
        { kind: "resub", label: "Resubscribe" },
        { kind: "gift_sub", label: "Gifted subs" },
        { kind: "raid", label: "Raid" },
        { kind: "channel_point_redeem", label: "Channel point redeem" },
        { kind: "mod_added", label: "Mod added" },
        { kind: "mod_removed", label: "Mod removed" },
        { kind: "hype_train_begin", label: "Hype train started" },
        { kind: "hype_train_progress", label: "Hype train progress" },
        { kind: "hype_train_end", label: "Hype train ended" },
        { kind: "charity_donate", label: "Charity donation" },
        { kind: "charity_start", label: "Charity campaign started" },
        { kind: "charity_progress", label: "Charity campaign progress" },
        { kind: "charity_stop", label: "Charity campaign ended" },
    ];

    var TOGGLES = [
        { field: "enabled", label: "On" },
        { field: "toast", label: "Toast" },
        { field: "chatbox", label: "Chat" },
        { field: "overhead", label: "Overhead" },
        { field: "twitch_chat", label: "Twitch chat" },
    ];

    var authToken = null;
    var draft = null;
    var loaded = false;

    function el(id) {
        return document.getElementById(id);
    }

    function showStatus(message) {
        el("status").classList.remove("hidden");
        el("settings").classList.add("hidden");
        el("status").textContent = message;
    }

    function setSaveStatus(message, isError) {
        var node = el("saveStatus");
        node.textContent = message;
        node.classList.toggle("error", !!isError);
    }

    function buildRow(entry) {
        var settings = draft[entry.kind];

        var row = document.createElement("div");
        row.className = "row" + (settings.enabled ? "" : " disabled");

        var label = document.createElement("div");
        label.className = "row-label";
        label.textContent = entry.label;
        row.appendChild(label);

        var toggles = document.createElement("div");
        toggles.className = "row-toggles";

        TOGGLES.forEach(function (toggle) {
            var wrapper = document.createElement("label");

            var input = document.createElement("input");
            input.type = "checkbox";
            input.checked = !!settings[toggle.field];
            input.addEventListener("change", function () {
                settings[toggle.field] = input.checked;
                row.classList.toggle("disabled", !settings.enabled);
            });

            var text = document.createElement("span");
            text.textContent = toggle.label;

            wrapper.appendChild(input);
            wrapper.appendChild(text);
            toggles.appendChild(wrapper);
        });
        row.appendChild(toggles);

        var templateWrap = document.createElement("div");
        templateWrap.className = "row-template";
        var templateInput = document.createElement("input");
        templateInput.type = "text";
        templateInput.value = settings.template || "";
        templateInput.addEventListener("input", function () {
            settings.template = templateInput.value;
        });
        templateWrap.appendChild(templateInput);
        row.appendChild(templateWrap);

        return row;
    }

    function renderRows() {
        var container = el("rows");
        container.innerHTML = "";
        EVENT_KINDS.forEach(function (entry) {
            if (draft[entry.kind]) {
                container.appendChild(buildRow(entry));
            }
        });
    }

    function loadSettings() {
        fetch(window.RUNESTREAM_EBS_BASE_URL + "/ext/settings", {
            headers: { Authorization: "Bearer " + authToken },
        })
            .then(function (response) {
                if (response.status === 403) {
                    throw new Error("only the broadcaster can edit these settings");
                }
                if (!response.ok) {
                    throw new Error("relay returned " + response.status);
                }
                return response.json();
            })
            .then(function (data) {
                draft = data;
                loaded = true;
                el("status").classList.add("hidden");
                el("settings").classList.remove("hidden");
                renderRows();
            })
            .catch(function (err) {
                showStatus("Could not reach RuneStream: " + err.message);
            });
    }

    function saveSettings() {
        if (!loaded) {
            return;
        }
        var button = el("saveButton");
        button.disabled = true;
        setSaveStatus("Saving...", false);

        fetch(window.RUNESTREAM_EBS_BASE_URL + "/ext/settings", {
            method: "POST",
            headers: {
                Authorization: "Bearer " + authToken,
                "Content-Type": "application/json",
            },
            body: JSON.stringify(draft),
        })
            .then(function (response) {
                button.disabled = false;
                if (!response.ok) {
                    throw new Error("relay returned " + response.status);
                }
                setSaveStatus("Saved", false);
            })
            .catch(function (err) {
                button.disabled = false;
                setSaveStatus("Could not save: " + err.message, true);
            });
    }

    el("saveButton").addEventListener("click", saveSettings);

    window.Twitch.ext.onAuthorized(function (auth) {
        authToken = auth.token;
        if (loaded) {
            return;
        }
        loadSettings();
    });
})();
