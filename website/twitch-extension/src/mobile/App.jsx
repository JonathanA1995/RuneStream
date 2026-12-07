import { useState } from "react";
import EquipmentPanel from "../overlay/EquipmentPanel";
import InventoryPanel from "../overlay/InventoryPanel";
import SkillsPanel from "../overlay/SkillsPanel";
import QuestsPanel from "../overlay/QuestsPanel";
import BitsPanel from "../overlay/BitsPanel";
import useRuneStreamData from "../shared/useRuneStreamData";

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
    } = useRuneStreamData();

    const visibleTabs = TABS.filter((tab) => tabVisible(settings, bitsAvailable, enabledEffects.length, tab.id));
    const [activeTab, setActiveTab] = useState(null);
    const currentTab = visibleTabs.some((t) => t.id === activeTab) ? activeTab : visibleTabs[0]?.id;

    if (!currentTab) {
        return (
            <div id="mobileApp">
                <div id="mobileStatus" role="status">
                    RuneStream has nothing to show right now.
                </div>
            </div>
        );
    }

    return (
        <div id="mobileApp">
            <div id="mobileTabBar" role="toolbar" aria-label="RuneStream loadout">
                {visibleTabs.map((tab) => (
                    <button
                        key={tab.id}
                        type="button"
                        className={"mobile-tab" + (currentTab === tab.id ? " active" : "")}
                        disabled={!latestLoadout && tab.id !== "bits"}
                        aria-pressed={currentTab === tab.id}
                        onClick={() => setActiveTab(tab.id)}
                    >
                        <img className={tab.svg ? "tab-icon-svg" : "tab-icon"} src={SPRITES + tab.icon} alt="" />
                        <span>{TAB_TITLES[tab.id]}</span>
                    </button>
                ))}
            </div>

            <div id="mobileBody" role="region" aria-label={TAB_TITLES[currentTab]}>
                {currentTab !== "bits" && lastError && !latestLoadout && (
                    <div id="mobileStatus" role="status">
                        {lastError}
                    </div>
                )}
                {currentTab !== "bits" && !lastError && !latestLoadout && (
                    <div id="mobileStatus" role="status">
                        <div className="spinner" />
                        <span>Loading loadout…</span>
                    </div>
                )}
                {(currentTab === "bits" || latestLoadout) && (
                    <>
                        {currentTab === "inventory" && (
                            <InventoryPanel
                                items={latestLoadout?.inventory}
                                moneyPouch={latestLoadout?.money_pouch}
                                showMoneyPouch={settings.moneyPouch}
                            />
                        )}
                        {currentTab === "equipment" && <EquipmentPanel items={latestLoadout?.equipment} weight={latestLoadout?.weight_kg} />}
                        {currentTab === "skills" && (
                            <SkillsPanel skills={latestLoadout?.skills} combatLevel={latestLoadout?.combat_level} questPoints={latestLoadout?.quest_points} />
                        )}
                        {currentTab === "quests" && <QuestsPanel quests={latestLoadout?.quests} questsTotal={latestLoadout?.quests_total} />}
                        {currentTab === "bits" && (
                            <BitsPanel
                                settings={settings}
                                bitProducts={bitProducts}
                                bitStatus={bitStatus}
                                bitSending={bitSending}
                                bitMessage={bitMessage}
                                onUseBits={useBits}
                            />
                        )}
                    </>
                )}
            </div>
        </div>
    );
}
