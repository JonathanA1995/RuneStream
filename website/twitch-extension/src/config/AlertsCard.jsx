import { useRef } from "react";
import Switch from "./Switch";

export default function AlertsCard({ settings, onChange, previewAlert, onPreviewAlert }) {
    const S = window.RuneStreamSettings;
    const alert = S.ALERTS.filter((x) => x.id === previewAlert)[0] || S.ALERTS[1];
    const previewSetting = settings.alerts[alert.id];
    const previewText = previewSetting.on ? S.fillTemplate(previewSetting.text, alert.sample) || " " : "(" + alert.name + " alert is off)";

    return (
        <>
            <div className="section-head column">
                <h2 id="h-alerts">Overhead text alerts</h2>
                <span className="hint">Your character says a message above their head when something happens on stream. Click a tag to add it.</span>
            </div>
            <div className="card clip">
                <div className="overhead" role="img" aria-label={"Preview of overhead text: " + previewText}>
                    <span className="overhead-text" style={{ color: previewSetting.on ? settings.alerts.colour : "#adadb8" }}>
                        {previewText}
                    </span>
                    <span className="overhead-label">Preview · {alert.name}</span>
                </div>
                <div id="alerts">
                    {S.ALERTS.map((a) => (
                        <AlertRow
                            key={a.id}
                            alert={a}
                            value={settings.alerts[a.id]}
                            previewing={previewAlert === a.id}
                            onPreview={() => onPreviewAlert(a.id)}
                            onChange={(updater) => onChange((s) => ({ ...s, alerts: { ...s.alerts, [a.id]: updater(s.alerts[a.id]) } }))}
                        />
                    ))}
                </div>
                <div className="row row-tint">
                    <label htmlFor="oh-colour" className="grow strong">
                        Text colour
                    </label>
                    <select
                        id="oh-colour"
                        className="select"
                        value={settings.alerts.colour}
                        onChange={(e) => onChange((s) => ({ ...s, alerts: { ...s.alerts, colour: e.target.value } }))}
                    >
                        {S.OVERHEAD_COLOURS.map((c) => (
                            <option key={c.value} value={c.value}>
                                {c.label}
                            </option>
                        ))}
                    </select>
                </div>
            </div>
        </>
    );
}

function AlertRow({ alert, value, previewing, onPreview, onChange }) {
    const S = window.RuneStreamSettings;
    const inputRef = useRef(null);

    return (
        <div className={"row alert" + (previewing ? " previewing" : "")}>
            <div className="alert-top">
                <div className="row-text">
                    <label htmlFor={"alert-" + alert.id}>{alert.name}</label>
                    <span>{alert.desc}</span>
                </div>
                <button type="button" className="btn-quiet" aria-pressed={previewing} onClick={onPreview}>
                    {previewing ? "Previewing" : "Preview"}
                </button>
                <Switch
                    id={"alert-" + alert.id}
                    checked={value.on}
                    onChange={(on) => {
                        onPreview();
                        onChange((v) => ({ ...v, on }));
                    }}
                />
            </div>

            {value.on && (
                <div className="alert-edit">
                    <div className="alert-line">
                        <label htmlFor={"alert-text-" + alert.id} className="sr-only">
                            {alert.name} message
                        </label>
                        <input
                            ref={inputRef}
                            type="text"
                            id={"alert-text-" + alert.id}
                            maxLength={S.ALERT_MAX_LENGTH}
                            value={value.text}
                            onChange={(e) => {
                                onPreview();
                                onChange((v) => ({ ...v, text: e.target.value.slice(0, S.ALERT_MAX_LENGTH) }));
                            }}
                            onFocus={onPreview}
                        />
                        <select
                            aria-label={alert.name + " duration"}
                            className="select"
                            value={value.duration}
                            onChange={(e) => onChange((v) => ({ ...v, duration: Number(e.target.value) }))}
                        >
                            {S.ALERT_DURATIONS.map((v) => (
                                <option key={v} value={v}>
                                    {v}s on screen
                                </option>
                            ))}
                        </select>
                    </div>

                    <div className="tags">
                        {alert.tags.map((tag) => (
                            <button
                                key={tag}
                                type="button"
                                className="tag"
                                onClick={() => {
                                    onPreview();
                                    onChange((v) => {
                                        const sep = !v.text || /\s$/.test(v.text) ? "" : " ";
                                        return { ...v, text: (v.text + sep + tag).slice(0, S.ALERT_MAX_LENGTH) };
                                    });
                                    const node = inputRef.current;
                                    if (node) {
                                        requestAnimationFrame(() => {
                                            node.focus();
                                            node.setSelectionRange(node.value.length, node.value.length);
                                        });
                                    }
                                }}
                            >
                                {tag}
                            </button>
                        ))}
                        <span className={"count" + (value.text.length >= S.ALERT_MAX_LENGTH - 5 ? " near" : "")}>
                            {value.text.length}/{S.ALERT_MAX_LENGTH}
                        </span>
                    </div>
                </div>
            )}
        </div>
    );
}
