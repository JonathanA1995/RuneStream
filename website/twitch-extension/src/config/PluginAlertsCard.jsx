import Switch from "./Switch";

const EVENT_KINDS = [
    { id: "follow", name: "New follower" },
    { id: "subscribe", name: "New subscriber" },
    { id: "resub", name: "Resubscriber" },
    { id: "gift_sub", name: "Gifted subs" },
    { id: "raid", name: "Raid" },
    { id: "channel_point_redeem", name: "Channel point redeem" },
    { id: "mod_added", name: "Mod added" },
    { id: "mod_removed", name: "Mod removed" },
    { id: "hype_train_begin", name: "Hype Train starts" },
    { id: "hype_train_progress", name: "Hype Train progress" },
    { id: "hype_train_end", name: "Hype Train ends" },
    { id: "charity_donate", name: "Charity donation" },
    { id: "charity_start", name: "Charity campaign starts" },
    { id: "charity_progress", name: "Charity campaign progress" },
    { id: "charity_stop", name: "Charity campaign ends" },
];

export default function PluginAlertsCard({ pluginSettings, onChange }) {
    if (!pluginSettings) {
        return null;
    }

    return (
        <>
            <div className="section-head column">
                <h2 id="h-plugin-alerts">In-game notifications</h2>
                <span className="hint">Shown directly in RuneScape while you play - viewers don't see these.</span>
            </div>
            <div className="card clip">
                {EVENT_KINDS.map((k) => {
                    const value = pluginSettings[k.id] || { enabled: false, overhead: true, toast: false };
                    return (
                        <div className="row" key={k.id}>
                            <div className="row-text grow">
                                <label htmlFor={"plugin-" + k.id}>{k.name}</label>
                            </div>
                            <div className="mode-choice">
                                <button
                                    type="button"
                                    className={"mode-btn" + (value.overhead ? " active" : "")}
                                    disabled={!value.enabled}
                                    onClick={() => onChange(k.id, (v) => ({ ...v, overhead: true, toast: false }))}
                                >
                                    Overhead text
                                </button>
                                <button
                                    type="button"
                                    className={"mode-btn" + (value.toast ? " active" : "")}
                                    disabled={!value.enabled}
                                    onClick={() => onChange(k.id, (v) => ({ ...v, overhead: false, toast: true }))}
                                >
                                    Toast
                                </button>
                            </div>
                            <Switch
                                id={"plugin-" + k.id}
                                checked={value.enabled}
                                onChange={(enabled) => onChange(k.id, (v) => ({ ...v, enabled }))}
                            />
                        </div>
                    );
                })}
            </div>
        </>
    );
}
