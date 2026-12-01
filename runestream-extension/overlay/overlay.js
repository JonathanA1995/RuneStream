(function () {
    "use strict";

    var POLL_INTERVAL_MS = 7000;
    var TABS = ["equipment", "inventory", "skills", "quests"];
    var INVENTORY_SLOT_COUNT = 28;
    var ITEM_ICON_URL = "https://secure.runescape.com/m=itemdb_rs/obj_sprite.gif?id=";
    var itemNameCache = {};

    var pollTimer = null;
    var activeTab = null;
    var latestLoadout = null;
    var lastError = null;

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

    function wikiDetailUrl(name) {
        return "https://runescape.wiki/images/" + encodeURIComponent(name.replace(/ /g, "_")) + "_detail.png";
    }

    function upgradeIconToWikiDetail(imgEl, itemId) {
        if (Object.prototype.hasOwnProperty.call(itemNameCache, itemId)) {
            if (itemNameCache[itemId]) {
                imgEl.src = wikiDetailUrl(itemNameCache[itemId]);
            }
            return;
        }

        fetch(window.RUNESTREAM_EBS_BASE_URL + "/item-name?id=" + itemId)
            .then(function (response) {
                return response.json();
            })
            .then(function (data) {
                itemNameCache[itemId] = data.name || null;
                if (data.name) {
                    imgEl.src = wikiDetailUrl(data.name);
                }
            })
            .catch(function () {
                itemNameCache[itemId] = null;
            });
    }

    function formatCount(n) {
        if (n >= 10000000) {
            return Math.floor(n / 1000000) + "M";
        }
        if (n >= 100000) {
            return Math.floor(n / 1000) + "K";
        }
        return String(n);
    }

    function renderInventoryGrid(container, items) {
        container.innerHTML = "";
        var bySlot = {};
        (items || []).forEach(function (item) {
            bySlot[item.slot] = item;
        });

        for (var slot = 0; slot < INVENTORY_SLOT_COUNT; slot++) {
            var cell = document.createElement("div");
            cell.className = "inv-slot";

            var item = bySlot[slot];
            if (item) {
                var icon = document.createElement("img");
                icon.className = "inv-icon";
                icon.src = ITEM_ICON_URL + item.item_id;
                icon.alt = itemName(item.item_id);
                cell.appendChild(icon);
                upgradeIconToWikiDetail(icon, item.item_id);

                if (item.count > 1) {
                    var count = document.createElement("span");
                    count.className = "inv-count";
                    count.textContent = formatCount(item.count);
                    cell.appendChild(count);
                }
            }

            container.appendChild(cell);
        }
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

    function renderLoadout(loadout) {
        renderItemGrid(el("equipment"), loadout.equipment);
        renderInventoryGrid(el("inventory"), loadout.inventory);
        renderSkills(el("skills"), loadout.skills);
        renderQuestSummary(el("questSummary"), loadout.quests);
    }

    function tabPanelId(tab) {
        return tab === "quests" ? "questSummary" : tab;
    }

    function showActiveTabPanel() {
        TABS.forEach(function (tab) {
            el(tabPanelId(tab)).classList.toggle("hidden", tab !== activeTab);
        });
    }

    function openFlyout(tab) {
        activeTab = tab;
        document.querySelectorAll(".tab").forEach(function (button) {
            button.classList.toggle("active", button.dataset.tab === tab);
        });
        el("flyout").classList.remove("hidden");

        if (lastError) {
            el("flyoutStatus").textContent = lastError;
            el("flyoutStatus").classList.remove("hidden");
            el("flyoutBody").classList.add("hidden");
            return;
        }
        if (!latestLoadout) {
            el("flyoutStatus").textContent = "Loading...";
            el("flyoutStatus").classList.remove("hidden");
            el("flyoutBody").classList.add("hidden");
            return;
        }
        el("flyoutStatus").classList.add("hidden");
        el("flyoutBody").classList.remove("hidden");
        showActiveTabPanel();
    }

    function closeFlyout() {
        activeTab = null;
        el("flyout").classList.add("hidden");
        document.querySelectorAll(".tab").forEach(function (button) {
            button.classList.remove("active");
        });
    }

    document.querySelectorAll(".tab").forEach(function (button) {
        button.addEventListener("click", function () {
            var tab = button.dataset.tab;
            if (activeTab === tab) {
                closeFlyout();
            } else {
                openFlyout(tab);
            }
        });
    });

    function pollLoadout(auth) {
        var url = window.RUNESTREAM_EBS_BASE_URL + "/ext/loadout";
        fetch(url, {
            headers: { Authorization: "Bearer " + auth.token },
        })
            .then(function (response) {
                if (response.status === 404) {
                    lastError = "This streamer hasn't connected RuneStream yet.";
                    latestLoadout = null;
                    return null;
                }
                if (!response.ok) {
                    throw new Error("relay returned " + response.status);
                }
                return response.json();
            })
            .then(function (loadout) {
                if (loadout) {
                    lastError = null;
                    latestLoadout = loadout;
                    renderLoadout(loadout);
                }
                if (activeTab) {
                    openFlyout(activeTab);
                }
            })
            .catch(function (err) {
                lastError = "Could not reach RuneStream: " + err.message;
                if (activeTab) {
                    openFlyout(activeTab);
                }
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
