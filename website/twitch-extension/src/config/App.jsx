import { useEffect, useRef, useState } from "react";
import Connection from "./Connection";
import PanelsCard from "./PanelsCard";
import BitsCard from "./BitsCard";
import AlertsCard from "./AlertsCard";
import PluginAlertsCard from "./PluginAlertsCard";
import PreviewSidebar from "./PreviewSidebar";
import SaveBar from "./SaveBar";

const SPRITES = window.RUNESTREAM_SPRITES_BASE || "sprites/";
const EBS = import.meta.env.VITE_EBS_BASE_URL;

export default function App() {
    const S = window.RuneStreamSettings;
    const [settings, setSettings] = useState(S.defaults());
    const [dirty, setDirty] = useState(false);
    const [saving, setSaving] = useState(false);
    const [saveMessage, setSaveMessage] = useState(null);
    const [saveCls, setSaveCls] = useState(null);
    const [previewAlert, setPreviewAlert] = useState("sub");
    const [connection, setConnection] = useState(null);
    const [pluginSettings, setPluginSettings] = useState(null);

    const authTokenRef = useRef(null);

    function updateSettings(updater) {
        setSettings(updater);
        setDirty(true);
        setSaveMessage(null);
        setSaveCls(null);
    }

    function updatePluginSettings(kind, updater) {
        setPluginSettings((prev) => {
            const current = (prev || {})[kind] || { enabled: false, overhead: true, toast: false };
            return { ...(prev || {}), [kind]: updater(current) };
        });
        setDirty(true);
        setSaveMessage(null);
        setSaveCls(null);
    }

    useEffect(() => {
        window.Twitch.ext.configuration.onChanged(() => {
            const seg = window.Twitch.ext.configuration.broadcaster;
            setSettings(S.parse(seg && seg.version === S.VERSION ? seg.content : null));
            setDirty(false);
        });

        window.Twitch.ext.onAuthorized((auth) => {
            authTokenRef.current = auth.token;
            fetch(EBS + "/ext/broadcaster/connection", { headers: { Authorization: "Bearer " + auth.token } })
                .then((r) => {
                    if (!r.ok) {
                        throw new Error(String(r.status));
                    }
                    return r.json();
                })
                .then((c) => setConnection(c))
                .catch(() => setConnection({ error: true }));

            fetch(EBS + "/ext/settings", { headers: { Authorization: "Bearer " + auth.token } })
                .then((r) => (r.ok ? r.json() : null))
                .then((data) => {
                    if (data) {
                        setPluginSettings(data);
                    }
                })
                .catch(() => {});
        });
    }, [S]);

    function save() {
        const json = JSON.stringify(settings);
        if (json.length > 5000) {
            setSaveMessage("Settings are too long to save. Shorten your alert messages.");
            setSaveCls("save-bad");
            return;
        }
        setSaving(true);
        window.Twitch.ext.configuration.set("broadcaster", S.VERSION, json);
        Promise.all([
            fetch(EBS + "/ext/broadcaster/settings", {
                method: "POST",
                headers: { Authorization: "Bearer " + authTokenRef.current, "Content-Type": "application/json" },
                body: json,
            }),
            pluginSettings
                ? fetch(EBS + "/ext/settings", {
                      method: "POST",
                      headers: { Authorization: "Bearer " + authTokenRef.current, "Content-Type": "application/json" },
                      body: JSON.stringify(pluginSettings),
                  })
                : Promise.resolve({ ok: true }),
        ])
            .then(([a, b]) => {
                if (!a.ok || !b.ok) {
                    throw new Error(a.status + "/" + b.status);
                }
                setSaving(false);
                setDirty(false);
                setSaveMessage("Saved. Viewers will see the changes within a few seconds.");
                setSaveCls("save-ok");
            })
            .catch(() => {
                setSaving(false);
                setSaveMessage("Saved for viewers, but RuneStream's server didn't get it. Bits and alerts may use old settings. Try saving again.");
                setSaveCls("save-bad");
            });
    }

    return (
        <div className="wrap">
            <header className="head">
                <img src={SPRITES + "logo-mark.svg"} width="30" height="30" alt="" />
                <div>
                    <h1>RuneStream settings</h1>
                    <p>Choose what viewers can see and do on your stream.</p>
                </div>
            </header>

            <div className="layout">
                <div className="main">
                    <Connection connection={connection} />
                    <section aria-labelledby="h-panels">
                        <h2 id="h-panels">Panels</h2>
                        <PanelsCard settings={settings} onChange={updateSettings} />
                    </section>
                    <section aria-labelledby="h-bits">
                        <BitsCard settings={settings} onChange={updateSettings} />
                    </section>
                    <section aria-labelledby="h-alerts">
                        <AlertsCard settings={settings} onChange={updateSettings} previewAlert={previewAlert} onPreviewAlert={setPreviewAlert} />
                    </section>
                    <section aria-labelledby="h-plugin-alerts">
                        <PluginAlertsCard pluginSettings={pluginSettings} onChange={updatePluginSettings} />
                    </section>
                    <SaveBar dirty={dirty} saving={saving} message={saveMessage} cls={saveCls} onSave={save} />
                </div>
                <PreviewSidebar settings={settings} />
            </div>
        </div>
    );
}
