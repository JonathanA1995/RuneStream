import EquipmentPanel from "./EquipmentPanel";
import InventoryPanel from "./InventoryPanel";
import SkillsPanel from "./SkillsPanel";
import QuestsPanel from "./QuestsPanel";
import BitsPanel from "./BitsPanel";
import DevEventButtons from "./DevEventButtons";
import useRuneStreamData from "../shared/useRuneStreamData";
import { useState } from "react";

const SPRITES = window.RUNESTREAM_SPRITES_BASE || "sprites/";

const TAB_TITLES = {
    inventory: "Inventory",
    equipment: "Worn equipment",
    skills: "Skills",
    quests: "Quests",
    bits: "Bit events",
};

const TABS = [
    { id: "inventory", icon: "icon_inventory.png" },
    { id: "equipment", icon: "icon_equipment.png" },
    { id: "skills", icon: "icon_skills.png" },
    { id: "quests", icon: "icon_quests.png" },
    { id: "bits", icon: "icon_bits.svg", svg: true },
];

function tabVisible(settings, bitsAvailable, enabledEffectsCount, tab) {
    if (tab === "bits") {
        return settings.panels.bits && bitsAvailable && enabledEffectsCount > 0;
    }
    return !!settings.panels[tab];
}

export default function App() {
    const {
        settings,
        latestLoadout,
        lastError,
        bitsAvailable,
        bitProducts,
        bitStatus,
        bitSending,
        bitMessage,
        enabledEffects,
        useBits,
        authTokenRef,
    } = useRuneStreamData();
    const [activeTab, setActiveTab] = useState(null);

    const anyVisible = TABS.some((tab) => tabVisible(settings, bitsAvailable, enabledEffects.length, tab.id));

    function toggleTab(tab) {
        setActiveTab((current) => (current === tab ? null : tab));
    }

    return (
        <>
        {window.RUNESTREAM_DEV_TOOLS && <DevEventButtons settings={settings} authTokenRef={authTokenRef} />}
        <div id="app" className={(anyVisible ? "" : "hidden ") + (activeTab ? "open" : "")}>
            <div id="tabBar" role="toolbar" aria-label="RuneStream loadout">
                {TABS.map((tab) => (
                    <button
                        key={tab.id}
                        type="button"
                        className={"tab" + (activeTab === tab.id ? " active" : "")}
                        hidden={!tabVisible(settings, bitsAvailable, enabledEffects.length, tab.id)}
                        disabled={!latestLoadout}
                        aria-expanded={activeTab === tab.id}
                        aria-controls="flyout"
                        onClick={() => toggleTab(tab.id)}
                    >
                        <img className={tab.svg ? "tab-icon-svg" : "tab-icon"} src={SPRITES + tab.icon} alt="" />
                        <span className="tab-label">{TAB_TITLES[tab.id]}</span>
                    </button>
                ))}
            </div>

            <div
                id="flyout"
                className={(activeTab ? "" : "hidden ") + (activeTab === "skills" ? "wide" : "")}
                role="region"
                aria-label={activeTab ? TAB_TITLES[activeTab] : undefined}
            >
                {activeTab && activeTab !== "bits" && lastError && !latestLoadout && (
                    <div id="flyoutStatus" role="status">
                        <span>{lastError}</span>
                    </div>
                )}
                {activeTab && activeTab !== "bits" && !lastError && !latestLoadout && (
                    <div id="flyoutStatus" role="status">
                        <div className="spinner" />
                        <span>Loading loadout…</span>
                    </div>
                )}
                {activeTab && (activeTab === "bits" || latestLoadout) && (
                    <div id="flyoutBody">
                        {activeTab === "inventory" && (
                            <InventoryPanel
                                items={latestLoadout?.inventory}
                                moneyPouch={latestLoadout?.money_pouch}
                                showMoneyPouch={settings.moneyPouch}
                            />
                        )}
                        {activeTab === "equipment" && <EquipmentPanel items={latestLoadout?.equipment} weight={latestLoadout?.weight_kg} />}
                        {activeTab === "skills" && (
                            <SkillsPanel skills={latestLoadout?.skills} combatLevel={latestLoadout?.combat_level} questPoints={latestLoadout?.quest_points} />
                        )}
                        {activeTab === "quests" && <QuestsPanel quests={latestLoadout?.quests} questsTotal={latestLoadout?.quests_total} />}
                        {activeTab === "bits" && (
                            <BitsPanel
                                settings={settings}
                                bitProducts={bitProducts}
                                bitStatus={bitStatus}
                                bitSending={bitSending}
                                bitMessage={bitMessage}
                                onUseBits={useBits}
                            />
                        )}
                    </div>
                )}
            </div>
        </div>
        </>
    );
}
