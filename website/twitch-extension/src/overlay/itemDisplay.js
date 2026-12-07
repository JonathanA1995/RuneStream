export const ITEM_ICON_URL = "https://secure.runescape.com/m=itemdb_rs/obj_sprite.gif?id=";
export const SLOT_ICON_URL = "https://runescape.wiki/images/";
export const MAX_LEVEL = 99;
export const SPRITES = window.RUNESTREAM_SPRITES_BASE || "sprites/";

export const SLOT_ICONS = {
    Head: "Head_slot.png", Cape: "Back_slot.png", Neck: "Neck_slot.png", Weapon: "Main_hand_slot.png",
    Body: "Torso_slot.png", "Off-hand": "Off-hand_slot.png", Legs: "Legs_slot.png", Hands: "Hands_slot.png",
    Feet: "Feet_slot.png", Ring: "Ring_slot.png", Ammo: "Ammo_slot.png", Pocket: "Pocket_slot.png",
};

export const EQUIP_LAYOUT = [
    null,                          { slot: 0, label: "Head" },  { slot: 17, label: "Pocket" },
    { slot: 1, label: "Cape" },    { slot: 2, label: "Neck" },  { slot: 13, label: "Ammo" },
    { slot: 3, label: "Weapon" },  { slot: 4, label: "Body" },  { slot: 5, label: "Off-hand" },
    null,                          { slot: 7, label: "Legs" },  null,
    { slot: 9, label: "Hands" },   { slot: 10, label: "Feet" }, { slot: 12, label: "Ring" },
];

export function itemName(itemId) {
    return (window.RUNESTREAM_ITEMS && window.RUNESTREAM_ITEMS[itemId]) || ("Item #" + itemId);
}

export function skillName(skillId) {
    return (window.RUNESTREAM_SKILLS && window.RUNESTREAM_SKILLS[skillId]) || ("Skill #" + skillId);
}

export function wikiDetailUrl(name) {
    return SLOT_ICON_URL + encodeURIComponent(name.replace(/ /g, "_")) + "_detail.png";
}

export function formatCount(n) {
    if (n >= 10000000) {
        return { text: Math.floor(n / 1000000) + "M", cls: "m" };
    }
    if (n >= 100000) {
        return { text: Math.floor(n / 1000) + "K", cls: "k" };
    }
    return { text: String(n), cls: "" };
}

const itemNameCache = {};
const itemNamePending = {};

export function lookupItemName(itemId) {
    if (Object.prototype.hasOwnProperty.call(itemNameCache, itemId)) {
        return Promise.resolve(itemNameCache[itemId]);
    }
    if (!itemNamePending[itemId]) {
        itemNamePending[itemId] = fetch(import.meta.env.VITE_EBS_BASE_URL + "/item-name?id=" + itemId)
            .then((response) => response.json())
            .then((data) => {
                itemNameCache[itemId] = data.name || null;
                return itemNameCache[itemId];
            })
            .catch(() => {
                itemNameCache[itemId] = null;
                return null;
            })
            .then((name) => {
                delete itemNamePending[itemId];
                return name;
            });
    }
    return itemNamePending[itemId];
}
