import { PANELS } from "./panelsData";

export default function PreviewSidebar({ settings }) {
    const S = window.RuneStreamSettings;
    const shown = PANELS.filter((p) => settings.panels[p.id]);
    const live = S.BIT_EFFECTS.filter((e) => settings.bits.rewards[e.id].on);
    const alertsOn = S.ALERTS.filter((x) => settings.alerts[x.id].on).length;

    return (
        <aside className="side" aria-labelledby="h-prev">
            <h2 id="h-prev">What viewers get</h2>
            <div className="card preview">
                <div className="stones" id="stones">
                    {shown.length === 0 ? (
                        <span className="none">Hidden</span>
                    ) : (
                        shown.map((p) => (
                            <div key={p.id} className="stone" title={p.name}>
                                <img src={p.icon} alt="" />
                            </div>
                        ))
                    )}
                </div>
                <ul id="summary">
                    <li>{shown.length ? shown.length + " of " + PANELS.length + " panels shown" : "Extension hidden from viewers"}</li>
                    {settings.panels.inventory && <li>{settings.moneyPouch ? "Money pouch shown" : "Money pouch hidden"}</li>}
                    {settings.panels.bits &&
                        (settings.bits.paused ? (
                            <li>Bit rewards paused</li>
                        ) : (
                            <>
                                <li>
                                    {live.length} Bit reward{live.length === 1 ? "" : "s"} on
                                </li>
                                {live.map((e) => (
                                    <li key={e.id}>
                                        · {e.name}: {settings.bits.rewards[e.id].price} Bits
                                    </li>
                                ))}
                            </>
                        ))}
                    <li>
                        {alertsOn} overhead alert{alertsOn === 1 ? "" : "s"} on
                    </li>
                </ul>
            </div>
        </aside>
    );
}
