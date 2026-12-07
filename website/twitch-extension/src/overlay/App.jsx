import { useEffect, useRef, useState } from "react";
import EquipmentPanel from "./EquipmentPanel";
import InventoryPanel from "./InventoryPanel";
import SkillsPanel from "./SkillsPanel";
import QuestsPanel from "./QuestsPanel";
import BitsPanel from "./BitsPanel";
import DevEventButtons from "./DevEventButtons";

const POLL_INTERVAL_MS = 2000;
const SPRITES = window.RUNESTREAM_SPRITES_BASE || "sprites/";
const EBS = import.meta.env.VITE_EBS_BASE_URL;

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
    const S = window.RuneStreamSettings;
    const [settings, setSettings] = useState(S.defaults());
    const [activeTab, setActiveTab] = useState(null);
    const [latestLoadout, setLatestLoadout] = useState(null);
    const [lastError, setLastError] = useState(null);
    const [bitsAvailable, setBitsAvailable] = useState(false);
    const [bitProducts, setBitProducts] = useState({});
    const [bitStatus, setBitStatus] = useState({ paused: false, cooldowns: {} });
    const [bitSending, setBitSending] = useState(null);
    const [bitMessage, setBitMessage] = useState("");

    const authTokenRef = useRef(null);

    useEffect(() => {
        function loadSettings() {
            const seg = window.Twitch.ext.configuration.broadcaster;
            setSettings(S.parse(seg && seg.version === S.VERSION ? seg.content : null));
        }
        window.Twitch.ext.configuration.onChanged(loadSettings);
        loadSettings();
    }, [S]);

    useEffect(() => {
        let pollTimer = null;

        function loadBitProducts() {
            if (!window.Twitch.ext.features.isBitsEnabled || !window.Twitch.ext.bits) {
                setBitsAvailable(false);
                return;
            }
            window.Twitch.ext.bits
                .getProducts()
                .then((products) => {
                    const bySku = {};
                    (products || []).forEach((p) => {
                        bySku[p.sku] = p;
                    });
                    setBitProducts(bySku);
                    setBitsAvailable(true);
                })
                .catch(() => setBitsAvailable(false));
        }

        function pollLoadout(token) {
            fetch(EBS + "/ext/loadout", { headers: { Authorization: "Bearer " + token } })
                .then((response) => {
                    if (response.status === 404) {
                        setLastError("This streamer hasn't connected RuneStream yet.");
                        setLatestLoadout(null);
                        return null;
                    }
                    if (!response.ok) {
                        throw new Error("relay returned " + response.status);
                    }
                    return response.json();
                })
                .then((loadout) => {
                    if (loadout) {
                        setLastError(null);
                        setLatestLoadout(loadout);
                    }
                })
                .catch(() => {
                    setLastError("Can't reach RuneStream right now. Retrying…");
                });
        }

        function pollBitStatus(token) {
            fetch(EBS + "/ext/bits/status", { headers: { Authorization: "Bearer " + token } })
                .then((response) => (response.ok ? response.json() : null))
                .then((status) => {
                    if (status) {
                        setBitStatus({ paused: !!status.paused, cooldowns: status.cooldowns || {} });
                    }
                })
                .catch(() => {});
        }

        window.Twitch.ext.features.onChanged((changed) => {
            if (changed.indexOf("isBitsEnabled") !== -1) {
                loadBitProducts();
            }
        });

        if (window.Twitch.ext.bits) {
            window.Twitch.ext.bits.onTransactionCancelled(() => setBitSending(null));
            window.Twitch.ext.bits.onTransactionComplete((transaction) => {
                if (transaction.initiator !== "current_user") {
                    return;
                }
                const effect = S.BIT_EFFECTS.filter(
                    (e) => transaction.product && transaction.product.sku.indexOf(e.id + "_") === 0
                )[0];
                fetch(EBS + "/ext/bits/redeem", {
                    method: "POST",
                    headers: { Authorization: "Bearer " + authTokenRef.current, "Content-Type": "application/json" },
                    body: JSON.stringify({ transactionReceipt: transaction.transactionReceipt, displayName: transaction.displayName }),
                })
                    .then((response) => {
                        if (!response.ok) {
                            throw new Error(String(response.status));
                        }
                        return response.json();
                    })
                    .then((result) => {
                        if (result.cooldowns) {
                            setBitStatus((prev) => ({ ...prev, cooldowns: result.cooldowns }));
                        }
                        setBitMessage("Sent! " + (effect ? effect.done : ""));
                    })
                    .catch(() => {
                        setBitMessage("Your Bits went through, but the effect couldn't be sent. The streamer has been told.");
                    })
                    .then(() => setBitSending(null));
            });
        }

        window.Twitch.ext.onAuthorized((auth) => {
            authTokenRef.current = auth.token;
            loadBitProducts();
            pollLoadout(auth.token);
            pollBitStatus(auth.token);
            if (pollTimer) {
                clearInterval(pollTimer);
            }
            pollTimer = setInterval(() => {
                pollLoadout(auth.token);
                pollBitStatus(auth.token);
            }, POLL_INTERVAL_MS);
        });

        return () => {
            if (pollTimer) {
                clearInterval(pollTimer);
            }
        };
    }, [S]);

    function useBits(effect) {
        const reward = settings.bits.rewards[effect.id];
        setBitSending(effect.id);
        setBitMessage("");
        window.Twitch.ext.bits.useBits(S.skuFor(effect.id, reward.price));
    }

    const enabledEffects = S.BIT_EFFECTS.filter((effect) => {
        const r = settings.bits.rewards[effect.id];
        return r && r.on && bitProducts[S.skuFor(effect.id, r.price)];
    });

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
