import Slot from "./Slot";
import { EQUIP_LAYOUT, SPRITES } from "./itemDisplay";

export default function EquipmentPanel({ items, weight }) {
    items = items || [];
    const hasSlots = items.length > 0 && items.every((item) => typeof item.slot === "number");

    const bySlot = {};
    if (hasSlots) {
        items.forEach((item) => {
            bySlot[item.slot] = item;
        });
    }

    return (
        <div className="tab-panel">
            {items.length === 0 ? (
                <div className="empty-note">Nothing equipped.</div>
            ) : hasSlots ? (
                <div className="equip-grid">
                    {EQUIP_LAYOUT.map((cell, i) =>
                        cell ? <Slot key={i} item={bySlot[cell.slot]} slotLabel={cell.label} /> : <div key={i} />
                    )}
                </div>
            ) : (
                <div className="equip-list">
                    {items.map((item, i) => (
                        <Slot key={i} item={item} />
                    ))}
                </div>
            )}
            <div className="stat-row" style={{ justifyContent: "center" }}>
                <div className="stat" title="Weight">
                    <img className="stat-icon" src={SPRITES + "icon_weight.png"} alt="" />
                    <span className="value">{(typeof weight === "number" ? weight : 0).toFixed(1)} kg</span>
                </div>
            </div>
        </div>
    );
}
