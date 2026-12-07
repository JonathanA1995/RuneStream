import { useEffect, useState } from "react";

export default function BitsPanel({ settings, bitProducts, bitStatus, bitSending, bitMessage, onUseBits }) {
    const S = window.RuneStreamSettings;
    const [now, setNow] = useState(Date.now());

    useEffect(() => {
        const id = setInterval(() => setNow(Date.now()), 1000);
        return () => clearInterval(id);
    }, []);

    const paused = settings.bits.paused || bitStatus.paused;
    const enabledEffects = S.BIT_EFFECTS.filter((effect) => {
        const r = settings.bits.rewards[effect.id];
        return r && r.on && bitProducts[S.skuFor(effect.id, r.price)];
    });

    return (
        <div className="tab-panel" aria-live="polite">
            <p className="bits-intro">
                {paused
                    ? "Bit events are paused right now."
                    : "Use Bits to mess with the streamer's game. Each effect has a short cooldown."}
            </p>
            {enabledEffects.map((effect) => {
                const reward = settings.bits.rewards[effect.id];
                const product = bitProducts[S.skuFor(effect.id, reward.price)];
                const cost = product && product.cost ? product.cost.amount : reward.price;
                const readyAt = bitStatus.cooldowns[effect.id] || 0;
                const left = Math.max(0, Math.ceil((readyAt - now) / 1000));
                const disabled = paused || left > 0 || !!bitSending;

                let label;
                if (bitSending === effect.id) {
                    label = "Waiting for Twitch…";
                } else if (left > 0) {
                    label = "Ready in " + left + "s";
                } else {
                    label = cost + " Bits";
                }

                return (
                    <div key={effect.id} className="bits-card">
                        <span className="bits-name">{effect.name}</span>
                        <span className="bits-desc">{effect.desc}</span>
                        <button
                            type="button"
                            className="bits-btn"
                            disabled={disabled}
                            aria-label={disabled ? effect.name + ": " + label : "Use " + cost + " Bits for " + effect.name}
                            onClick={() => onUseBits(effect)}
                        >
                            <span className="bits-gem" aria-hidden="true" />
                            <span>{label}</span>
                        </button>
                    </div>
                );
            })}
            {bitMessage && <div className="bits-message">{bitMessage}</div>}
        </div>
    );
}
