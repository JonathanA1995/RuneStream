import { useEffect, useRef, useState } from "react";

const POLL_INTERVAL_MS = 2000;
const EBS = import.meta.env.VITE_EBS_BASE_URL;

export default function useRuneStreamData() {
    const S = window.RuneStreamSettings;
    const [settings, setSettings] = useState(S.defaults());
    const [latestLoadout, setLatestLoadout] = useState(null);
    const [lastError, setLastError] = useState(null);
    const [bitsAvailable, setBitsAvailable] = useState(false);
    const [bitProducts, setBitProducts] = useState({});
    const [bitStatus, setBitStatus] = useState({ paused: false, cooldowns: {} });
    const [bitSending, setBitSending] = useState(null);
    const [bitMessage, setBitMessage] = useState("");

    const authTokenRef = useRef(null);

    useEffect(() => {
        function loadSettings() {
            const seg = window.Twitch.ext.configuration.broadcaster;
            setSettings(S.parse(seg && seg.version === S.VERSION ? seg.content : null));
        }
        window.Twitch.ext.configuration.onChanged(loadSettings);
        loadSettings();
    }, [S]);

    useEffect(() => {
        let pollTimer = null;

        function loadBitProducts() {
            if (!window.Twitch.ext.features.isBitsEnabled || !window.Twitch.ext.bits) {
                setBitsAvailable(false);
                return;
            }
            window.Twitch.ext.bits
                .getProducts()
                .then((products) => {
                    const bySku = {};
                    (products || []).forEach((p) => {
                        bySku[p.sku] = p;
                    });
                    setBitProducts(bySku);
                    setBitsAvailable(true);
                })
                .catch(() => setBitsAvailable(false));
        }

        function pollLoadout(token) {
            fetch(EBS + "/ext/loadout", { headers: { Authorization: "Bearer " + token } })
                .then((response) => {
                    if (response.status === 404) {
                        setLastError("This streamer hasn't connected RuneStream yet.");
                        setLatestLoadout(null);
                        return null;
                    }
                    if (!response.ok) {
                        throw new Error("relay returned " + response.status);
                    }
                    return response.json();
                })
                .then((loadout) => {
                    if (loadout) {
                        setLastError(null);
                        setLatestLoadout(loadout);
                    }
                })
                .catch(() => {
                    setLastError("Can't reach RuneStream right now. Retrying…");
                });
        }

        function pollBitStatus(token) {
            fetch(EBS + "/ext/bits/status", { headers: { Authorization: "Bearer " + token } })
                .then((response) => (response.ok ? response.json() : null))
                .then((status) => {
                    if (status) {
                        setBitStatus({ paused: !!status.paused, cooldowns: status.cooldowns || {} });
                    }
                })
                .catch(() => {});
        }

        window.Twitch.ext.features.onChanged((changed) => {
            if (changed.indexOf("isBitsEnabled") !== -1) {
                loadBitProducts();
            }
        });

        if (window.Twitch.ext.bits) {
            window.Twitch.ext.bits.onTransactionCancelled(() => setBitSending(null));
            window.Twitch.ext.bits.onTransactionComplete((transaction) => {
                if (transaction.initiator !== "current_user") {
                    return;
                }
                const effect = S.BIT_EFFECTS.filter(
                    (e) => transaction.product && transaction.product.sku.indexOf(e.id + "_") === 0
                )[0];
                fetch(EBS + "/ext/bits/redeem", {
                    method: "POST",
                    headers: { Authorization: "Bearer " + authTokenRef.current, "Content-Type": "application/json" },
                    body: JSON.stringify({ transactionReceipt: transaction.transactionReceipt, displayName: transaction.displayName }),
                })
                    .then((response) => {
                        if (!response.ok) {
                            throw new Error(String(response.status));
                        }
                        return response.json();
                    })
                    .then((result) => {
                        if (result.cooldowns) {
                            setBitStatus((prev) => ({ ...prev, cooldowns: result.cooldowns }));
                        }
                        setBitMessage("Sent! " + (effect ? effect.done : ""));
                    })
                    .catch(() => {
                        setBitMessage("Your Bits went through, but the effect couldn't be sent. The streamer has been told.");
                    })
                    .then(() => setBitSending(null));
            });
        }

        window.Twitch.ext.onAuthorized((auth) => {
            authTokenRef.current = auth.token;
            loadBitProducts();
            pollLoadout(auth.token);
            pollBitStatus(auth.token);
            if (pollTimer) {
                clearInterval(pollTimer);
            }
            pollTimer = setInterval(() => {
                pollLoadout(auth.token);
                pollBitStatus(auth.token);
            }, POLL_INTERVAL_MS);
        });

        return () => {
            if (pollTimer) {
                clearInterval(pollTimer);
            }
        };
    }, [S]);

    function useBits(effect) {
        const reward = settings.bits.rewards[effect.id];
        setBitSending(effect.id);
        setBitMessage("");
        window.Twitch.ext.bits.useBits(S.skuFor(effect.id, reward.price));
    }

    const enabledEffects = S.BIT_EFFECTS.filter((effect) => {
        const r = settings.bits.rewards[effect.id];
        return r && r.on && bitProducts[S.skuFor(effect.id, r.price)];
    });

    return {
        settings,
        latestLoadout,
        lastError,
        bitsAvailable,
        bitProducts,
        bitStatus,
        bitSending,
        bitMessage,
        enabledEffects,
        useBits,
        authTokenRef,
    };
}
