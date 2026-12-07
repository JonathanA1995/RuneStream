import { useEffect, useState } from "react";
import { ITEM_ICON_URL, SLOT_ICONS, SLOT_ICON_URL, formatCount, itemName, lookupItemName, wikiDetailUrl } from "./itemDisplay";

function ItemIcon({ itemId }) {
    const [src, setSrc] = useState(ITEM_ICON_URL + itemId);

    useEffect(() => {
        setSrc(ITEM_ICON_URL + itemId);
        let cancelled = false;
        lookupItemName(itemId).then((name) => {
            if (!cancelled && name) {
                setSrc(wikiDetailUrl(name));
            }
        });
        return () => {
            cancelled = true;
        };
    }, [itemId]);

    return (
        <img
            className="slot-icon"
            alt=""
            src={src}
            onError={() => setSrc(ITEM_ICON_URL + itemId)}
        />
    );
}

function EmptySlotIcon({ slotLabel }) {
    const [failed, setFailed] = useState(false);
    if (failed) {
        return <span className="slot-label">{slotLabel}</span>;
    }
    return (
        <img
            className="slot-icon slot-empty-icon"
            src={SLOT_ICON_URL + SLOT_ICONS[slotLabel]}
            alt={"Empty " + slotLabel.toLowerCase() + " slot"}
            onError={() => setFailed(true)}
        />
    );
}

export default function Slot({ item, slotLabel }) {
    if (!item) {
        return <div className="slot">{slotLabel && SLOT_ICONS[slotLabel] ? <EmptySlotIcon slotLabel={slotLabel} /> : null}</div>;
    }

    const name = itemName(item.item_id);
    const label = item.count > 1 ? name + " x" + item.count : name;
    const count = item.count > 1 ? formatCount(item.count) : null;

    return (
        <div className="slot filled" role="img" aria-label={label}>
            <ItemIcon itemId={item.item_id} />
            {count && <span className={"slot-count " + count.cls}>{count.text}</span>}
        </div>
    );
}
