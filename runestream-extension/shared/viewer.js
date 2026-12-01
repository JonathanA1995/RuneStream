(function () {
    "use strict";

    var POLL_INTERVAL_MS = 7000;
    var pollTimer = null;

    function el(id) {
        return document.getElementById(id);
    }

    function itemName(itemId) {
        return window.RUNESTREAM_ITEMS[itemId] || ("#" + itemId);
    }

    function skillName(skillId) {
        return window.RUNESTREAM_SKILLS[skillId] || ("Skill #" + skillId);
    }

    function renderItemGrid(container, items) {
        container.innerHTML = "";
        if (!items || items.length === 0) {
            container.textContent = "(empty)";
            return;
        }
        items.forEach(function (item) {
            var pill = document.createElement("span");
            pill.className = "item-pill";
            pill.textContent = itemName(item.item_id);
            if (item.count > 1) {
                var count = document.createElement("span");
                count.className = "count";
                count.textContent = "x" + item.count;
                pill.appendChild(count);
            }
            container.appendChild(pill);
        });
    }

    function renderSkills(container, skills) {
        container.innerHTML = "";
        var sorted = (skills || []).slice().sort(function (a, b) {
            return a.skill_id - b.skill_id;
        });
        sorted.forEach(function (skill) {
            var row = document.createElement("div");
            row.className = "skill-row";

            var name = document.createElement("span");
            name.textContent = skillName(skill.skill_id);

            var level = document.createElement("span");
            level.className = "level";
            level.textContent = skill.level;

            row.appendChild(name);
            row.appendChild(level);
            container.appendChild(row);
        });
    }

    function renderQuestSummary(container, quests) {
        var finished = 0;
        var started = 0;
        (quests || []).forEach(function (quest) {
            if (quest.finished) {
                finished = finished + 1;
            } else if (quest.started) {
                started = started + 1;
            }
        });
        container.textContent = finished + " completed, " + started + " in progress";
    }

    function render(loadout) {
        el("status").classList.add("hidden");
        el("loadout").classList.remove("hidden");

        el("displayName").textContent = loadout.display_name || "";
        el("weight").textContent = (loadout.weight_kg || 0).toFixed(1) + " kg";

        renderItemGrid(el("equipment"), loadout.equipment);
        renderItemGrid(el("inventory"), loadout.inventory);
        renderSkills(el("skills"), loadout.skills);
        renderQuestSummary(el("questSummary"), loadout.quests);
    }

    function showStatus(message) {
        el("status").classList.remove("hidden");
        el("loadout").classList.add("hidden");
        el("status").textContent = message;
    }

    function pollLoadout(auth) {
        var url = window.RUNESTREAM_EBS_BASE_URL + "/ext/loadout";
        fetch(url, {
            headers: { Authorization: "Bearer " + auth.token },
        })
            .then(function (response) {
                if (response.status === 404) {
                    showStatus("This streamer hasn't connected RuneStream yet.");
                    return null;
                }
                if (!response.ok) {
                    throw new Error("relay returned " + response.status);
                }
                return response.json();
            })
            .then(function (loadout) {
                if (loadout) {
                    render(loadout);
                }
            })
            .catch(function (err) {
                showStatus("Could not reach RuneStream: " + err.message);
            });
    }

    window.Twitch.ext.onAuthorized(function (auth) {
        pollLoadout(auth);
        if (pollTimer) {
            clearInterval(pollTimer);
        }
        pollTimer = setInterval(function () {
            pollLoadout(auth);
        }, POLL_INTERVAL_MS);
    });
})();
