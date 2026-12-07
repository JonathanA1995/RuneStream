import Slot from "./Slot";
import { formatCount, SPRITES } from "./itemDisplay";

const INVENTORY_SLOT_COUNT = 28;

export default function InventoryPanel({ items, moneyPouch, showMoneyPouch }) {
    const bySlot = {};
    (items || []).forEach((item) => {
        bySlot[item.slot] = item;
    });

    const pouchValue = typeof moneyPouch === "number" ? moneyPouch : 0;
    const count = formatCount(pouchValue);

    return (
        <div className="tab-panel">
            <div className="inventory-grid">
                {Array.from({ length: INVENTORY_SLOT_COUNT }, (_, slot) => (
                    <Slot key={slot} item={bySlot[slot]} />
                ))}
            </div>
            {showMoneyPouch && (
                <div className="money-pouch" title="Money pouch" role="img" aria-label={"Money pouch: " + pouchValue.toLocaleString() + " coins"}>
                    <img className="money-pouch-icon" src={SPRITES + "icon_money_pouch.png"} alt="" />
                    <span className={"money-pouch-value " + count.cls}>{pouchValue.toLocaleString()}</span>
                </div>
            )}
        </div>
    );
}
