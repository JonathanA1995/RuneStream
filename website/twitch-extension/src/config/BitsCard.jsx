import Switch from "./Switch";

const SPRITES = window.RUNESTREAM_SPRITES_BASE || "sprites/";

export default function BitsCard({ settings, onChange }) {
    const S = window.RuneStreamSettings;
    const off = !settings.panels.bits;

    return (
        <>
            <div className="section-head">
                <h2 id="h-bits">Bit rewards</h2>
                <span className="hint" id="bits-note">
                    {off ? "Turn on the Bit events panel to use these." : "Prices and cooldowns are per reward."}
                </span>
            </div>
            <div className={"card" + (off ? " off" : "")} id="bits-card">
                <div className="row row-tint">
                    <div className="row-text">
                        <label htmlFor="bits-paused">Pause all Bit rewards</label>
                        <span>Handy for risky content like Hardcore or boss kills. Viewers see them as paused.</span>
                    </div>
                    <Switch
                        id="bits-paused"
                        checked={settings.bits.paused}
                        disabled={off}
                        onChange={(on) => onChange((s) => ({ ...s, bits: { ...s.bits, paused: on } }))}
                    />
                </div>
                <div id="rewards">
                    {S.BIT_EFFECTS.map((effect) => {
                        const r = settings.bits.rewards[effect.id];
                        return (
                            <div key={effect.id} className="row wrap-row">
                                <div className="row-text" style={{ flex: "1 1 200px" }}>
                                    <label htmlFor={"reward-" + effect.id}>{effect.name}</label>
                                    <span>{effect.desc.replace("the streamer's", "your")}</span>
                                </div>
                                <div className="controls">
                                    <img src={SPRITES + "icon_bits.svg"} alt="" className="gem" />
                                    <select
                                        id={"price-" + effect.id}
                                        aria-label={effect.name + " price"}
                                        className="select"
                                        value={r.price}
                                        disabled={!r.on || off}
                                        onChange={(e) =>
                                            onChange((s) => ({
                                                ...s,
                                                bits: {
                                                    ...s.bits,
                                                    rewards: { ...s.bits.rewards, [effect.id]: { ...s.bits.rewards[effect.id], price: Number(e.target.value) } },
                                                },
                                            }))
                                        }
                                    >
                                        {S.BIT_PRICES.map((v) => (
                                            <option key={v} value={v}>
                                                {v} Bits
                                            </option>
                                        ))}
                                    </select>
                                    <select
                                        id={"cooldown-" + effect.id}
                                        aria-label={effect.name + " cooldown"}
                                        className="select"
                                        value={r.cooldown}
                                        disabled={!r.on || off}
                                        onChange={(e) =>
                                            onChange((s) => ({
                                                ...s,
                                                bits: {
                                                    ...s.bits,
                                                    rewards: { ...s.bits.rewards, [effect.id]: { ...s.bits.rewards[effect.id], cooldown: Number(e.target.value) } },
                                                },
                                            }))
                                        }
                                    >
                                        {S.BIT_COOLDOWNS.map((v) => (
                                            <option key={v} value={v}>
                                                {v < 60 ? v + "s" : v / 60 + "m"} cooldown
                                            </option>
                                        ))}
                                    </select>
                                    <Switch
                                        id={"reward-" + effect.id}
                                        checked={r.on}
                                        disabled={off}
                                        onChange={(on) =>
                                            onChange((s) => ({
                                                ...s,
                                                bits: { ...s.bits, rewards: { ...s.bits.rewards, [effect.id]: { ...s.bits.rewards[effect.id], on } } },
                                            }))
                                        }
                                    />
                                </div>
                            </div>
                        );
                    })}
                </div>
            </div>
        </>
    );
}
