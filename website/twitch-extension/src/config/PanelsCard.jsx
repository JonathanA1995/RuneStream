import Switch from "./Switch";
import { PANELS } from "./panelsData";

export default function PanelsCard({ settings, onChange }) {
    return (
        <div className="card" id="panels">
            {PANELS.map((p) => (
                <div key={p.id}>
                    <div className="row">
                        <img src={p.icon} alt="" className="row-icon" />
                        <div className="row-text">
                            <label htmlFor={"panel-" + p.id}>{p.name}</label>
                            <span>{p.desc}</span>
                        </div>
                        <Switch
                            id={"panel-" + p.id}
                            checked={settings.panels[p.id]}
                            onChange={(on) => onChange((s) => ({ ...s, panels: { ...s.panels, [p.id]: on } }))}
                        />
                    </div>

                    {p.id === "inventory" && (
                        <div className="row row-sub">
                            <div className="row-text">
                                <label htmlFor="money-pouch">Show money pouch</label>
                                <span>Your coin total under the inventory.</span>
                            </div>
                            <Switch
                                id="money-pouch"
                                checked={settings.moneyPouch && settings.panels.inventory}
                                disabled={!settings.panels.inventory}
                                onChange={(on) => onChange((s) => ({ ...s, moneyPouch: on }))}
                            />
                        </div>
                    )}
                </div>
            ))}
        </div>
    );
}
