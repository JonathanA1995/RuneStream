window.RUNESTREAM_EBS_BASE_URL = window.RUNESTREAM_EBS_BASE_URL || "http://localhost:8080";
window.RUNESTREAM_ITEMS = window.RUNESTREAM_ITEMS || {
    1: "Elite sirenic mask", 2: "Igneous Kal-Zuk", 3: "Essence of Finality amulet", 4: "Bow of the Last Guardian",
    5: "Elite sirenic hauberk", 6: "Elite sirenic chaps", 7: "Pernix's gloves", 8: "Glaiven boots", 10: "Wen arrows",
    12: "Erethdor's grimoire", 20: "Super Saradomin brew (4)", 21: "Elder overload salve (6)", 22: "Coins", 23: "Rocktail soup",
};
window.RUNESTREAM_SKILLS = window.RUNESTREAM_SKILLS || ["Attack", "Defence", "Strength", "Constitution", "Ranged", "Prayer", "Magic",
    "Cooking", "Woodcutting", "Fletching", "Fishing", "Firemaking", "Crafting", "Smithing", "Mining", "Herblore", "Agility",
    "Thieving", "Slayer", "Farming", "Runecrafting", "Hunter", "Construction", "Summoning", "Dungeoneering", "Divination",
    "Invention", "Archaeology", "Necromancy"].reduce(function (m, n, i) { m[i] = n; return m; }, {});
