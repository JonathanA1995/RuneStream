import { useState } from "react";

const EBS = import.meta.env.VITE_EBS_BASE_URL;

const RELAY_EVENT = {
    follow: { kind: "follow", fields: () => ({}) },
    sub: { kind: "subscribe", fields: () => ({}) },
    resub: { kind: "resub", fields: (s) => ({ cumulative_months: Number(s.months) || 0 }) },
    gift: { kind: "gift_sub", fields: (s) => ({ total: Number(s.count) || 0 }) },
    raid: { kind: "raid", fields: (s) => ({ viewers: Number(s.viewers) || 0 }) },
};

export default function DevEventButtons({ settings, authTokenRef }) {
    const S = window.RuneStreamSettings;
    const [toasts, setToasts] = useState([]);
    const [injectError, setInjectError] = useState(null);

    function fire(alert) {
        const a = settings.alerts[alert.id];
        const text = a.on ? S.fillTemplate(a.text, alert.sample) : "(" + alert.name + " alert is off)";
        const id = Date.now() + "-" + alert.id;
        setToasts((prev) => [...prev, { id, text, colour: settings.alerts.colour }]);
        setTimeout(() => {
            setToasts((prev) => prev.filter((t) => t.id !== id));
        }, (a.duration || 5) * 1000);

        const relayEvent = RELAY_EVENT[alert.id];
        if (window.RUNESTREAM_DEV_MOCK_API || !relayEvent) {
            return;
        }
        setInjectError(null);
        fetch(EBS + "/ext/events/inject", {
            method: "POST",
            headers: { Authorization: "Bearer " + authTokenRef.current, "Content-Type": "application/json" },
            body: JSON.stringify({
                kind: relayEvent.kind,
                viewerName: alert.sample.name,
                fields: relayEvent.fields(alert.sample),
            }),
        })
            .then((r) => {
                if (!r.ok) {
                    throw new Error(String(r.status));
                }
            })
            .catch((err) => setInjectError("Relay didn't take it (" + err.message + ")"));
    }

    function fireBitsEffect(effect) {
        if (window.RUNESTREAM_DEV_MOCK_API) {
            return;
        }
        setInjectError(null);
        fetch(EBS + "/ext/events/inject", {
            method: "POST",
            headers: { Authorization: "Bearer " + authTokenRef.current, "Content-Type": "application/json" },
            body: JSON.stringify({
                kind: "bits_effect",
                viewerName: "dev",
                fields: { effect },
            }),
        })
            .then((r) => {
                if (!r.ok) {
                    throw new Error(String(r.status));
                }
            })
            .catch((err) => setInjectError("Relay didn't take it (" + err.message + ")"));
    }

    return (
        <div style={{ position: "fixed", top: 12, right: 12, zIndex: 1000, display: "flex", flexDirection: "column", alignItems: "flex-end", gap: 8, fontFamily: "Segoe UI, Arial, sans-serif", pointerEvents: "auto" }}>
            <div style={{ display: "flex", flexDirection: "column", gap: 4, background: "rgba(12,10,7,.75)", padding: 8, borderRadius: 4 }}>
                <span style={{ color: "#a8987a", fontSize: 11, textTransform: "uppercase", letterSpacing: "0.04em" }}>Dev: fake an event</span>
                {S.ALERTS.map((alert) => (
                    <button
                        key={alert.id}
                        type="button"
                        onClick={() => fire(alert)}
                        style={{
                            font: "inherit", fontSize: 12, fontWeight: 600, color: "#f0e3c2", background: "#1a140d",
                            border: "1px solid #4a3b26", borderRadius: 3, padding: "4px 10px", cursor: "pointer", textAlign: "left",
                        }}
                    >
                        {alert.name}
                    </button>
                ))}
            </div>

            <div style={{ display: "flex", flexDirection: "column", gap: 4, background: "rgba(12,10,7,.75)", padding: 8, borderRadius: 4 }}>
                <span style={{ color: "#a8987a", fontSize: 11, textTransform: "uppercase", letterSpacing: "0.04em" }}>Dev: fake a bits effect</span>
                {S.BIT_EFFECTS.map((effect) => (
                    <button
                        key={effect.id}
                        type="button"
                        onClick={() => fireBitsEffect(effect.id)}
                        style={{
                            font: "inherit", fontSize: 12, fontWeight: 600, color: "#f0e3c2", background: "#1a140d",
                            border: "1px solid #4a3b26", borderRadius: 3, padding: "4px 10px", cursor: "pointer", textAlign: "left",
                        }}
                    >
                        {effect.name}
                    </button>
                ))}
            </div>

            {injectError && (
                <div style={{ maxWidth: 220, fontSize: 11, color: "#ff8280", background: "rgba(12,10,7,.75)", padding: "4px 8px", borderRadius: 4 }}>
                    {injectError}
                </div>
            )}

            {toasts.map((t) => (
                <div
                    key={t.id}
                    style={{
                        maxWidth: 260, padding: "6px 10px", borderRadius: 3, background: "rgba(14,14,16,.85)",
                        color: t.colour, fontWeight: 700, fontSize: 13, textAlign: "right",
                        textShadow: "1px 1px 0 #000, -1px 1px 0 #000, 1px -1px 0 #000, -1px -1px 0 #000",
                    }}
                >
                    {t.text}
                </div>
            ))}
        </div>
    );
}
