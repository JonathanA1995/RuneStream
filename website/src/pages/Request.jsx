import { useEffect, useMemo, useState } from "react";
import useSeo from "../lib/useSeo.js";
import { fetchEmoteChannels, normalise, postEmoteRequest } from "../lib/api.js";

const ICONS = {
    twitch: <svg width="13" height="14" viewBox="0 0 22 24" aria-hidden="true"><use href="#icon-twitch" /></svg>,
    youtube: <svg width="18" height="13" viewBox="0 0 28 20" aria-hidden="true"><use href="#icon-youtube" /></svg>,
};

export default function Request() {
    useSeo({
        title: "Request emotes – RuneStream – Stream chat, loadouts and overlays for RS3",
        description: "Request a Twitch or YouTube channel's emotes and badges for the RuneStream chat panel. Anyone can request any channel.",
        path: "/request",
    });

    const [channels, setChannels] = useState([]);
    const [channelsLoaded, setChannelsLoaded] = useState(false);
    const [channelsFailed, setChannelsFailed] = useState(false);
    const [search, setSearch] = useState("");
    const [platform, setPlatform] = useState("twitch");
    const [name, setName] = useState("");
    const [status, setStatus] = useState(null);

    useEffect(() => {
        fetchEmoteChannels()
            .then((list) => {
                setChannels(list);
                setChannelsLoaded(true);
            })
            .catch(() => setChannelsFailed(true));
    }, []);

    const shown = useMemo(() => {
        const q = search.trim().toLowerCase().replace(/^@/, "");
        return q ? channels.filter((c) => c.name.replace(/^@/, "").toLowerCase().includes(q)) : channels;
    }, [channels, search]);

    function handlePlatform(p) {
        setPlatform(p);
        setStatus(null);
    }

    function handleSubmit(e) {
        e.preventDefault();
        const normalised = normalise(name, platform);
        if (!normalised || normalised === "@") {
            setStatus({ kind: "form-error", title: "Type a username first." });
            return;
        }
        const label = normalised + (platform === "twitch" ? " on Twitch" : " on YouTube");
        setStatus({ kind: "checking", title: "Looking for " + label + "…", sub: "Checking the channel exists." });

        postEmoteRequest(channels, platform, normalised)
            .then((res) => {
                if (res.result === "requested") {
                    setChannels((prev) => [{ name: res.name || normalised, platform, status: "requested" }, ...prev]);
                    setName("");
                    setStatus({ kind: "ok", title: "Found " + label + ". Request sent.", sub: "It'll be in the next weekly update." });
                } else if (res.result === "already_added" || res.result === "already_requested") {
                    setStatus({
                        kind: "exists",
                        title: label + " is already " + (res.result === "already_added" ? "added" : "requested") + ".",
                        sub: "No need to send it again. It's in the list on the left.",
                    });
                } else if (res.result === "rate_limited") {
                    setStatus({ kind: "bad", title: "Too many requests.", sub: "Try again in a bit." });
                } else {
                    setStatus({ kind: "bad", title: "Couldn't find " + label + ".", sub: "Check the spelling and the platform, then try again." });
                }
            })
            .catch(() => setStatus({ kind: "bad", title: "Something went wrong.", sub: "Your request wasn't sent. Try again in a minute." }));
    }

    return (
        <main className="container main">
            <h1 className="page-title">Request emotes and badges</h1>
            <p className="lead">Get a channel's emotes and badges into the chat panel - yours or any other, anyone can request one. Requests are added once a week. Prefer GitHub? <a href="https://github.com/JonathanA1995/RuneStream/pulls">Open a pull request</a>.</p>
            <div className="request-layout">
                <aside className="added card" aria-labelledby="added-title">
                    <div className="added-head">
                        <h2 id="added-title">Already added</h2>
                        <span className="mono-note">{search ? `${shown.length} of ${channels.length}` : `${channels.length} channels`}</span>
                    </div>
                    <div className="added-search">
                        <label htmlFor="added-search" className="sr-only">Search added channels</label>
                        <input id="added-search" type="search" autoComplete="off" placeholder="Search channels" value={search} onChange={(e) => setSearch(e.target.value)} />
                    </div>
                    <ul className="channel-list">
                        {!channelsLoaded && !channelsFailed && <li className="empty">Loading…</li>}
                        {channelsFailed && <li className="empty">Couldn't load the list. Refresh to try again.</li>}
                        {channelsLoaded && shown.map((c) => (
                            <li key={c.platform + ":" + c.name}>
                                <span className="ico">{ICONS[c.platform]}<span className="sr-only">{c.platform === "twitch" ? "Twitch:" : "YouTube:"}</span></span>
                                <span className="name">{c.name}</span>
                                {c.status === "requested" && <span className="note">requested</span>}
                            </li>
                        ))}
                        {channelsLoaded && !shown.length && (
                            <li className="empty">{channels.length ? `No channel matches "${search}".` : "No channels yet."}</li>
                        )}
                    </ul>
                </aside>

                <form className="request-form" onSubmit={handleSubmit} noValidate>
                    <h2>Request a channel</h2>
                    <fieldset className="field">
                        <legend>Platform</legend>
                        <div className="platform-pick">
                            <button type="button" aria-pressed={platform === "twitch"} onClick={() => handlePlatform("twitch")}>
                                <svg width="15" height="16" viewBox="0 0 22 24" aria-hidden="true"><use href="#icon-twitch" /></svg><span>Twitch</span>
                            </button>
                            <button type="button" aria-pressed={platform === "youtube"} onClick={() => handlePlatform("youtube")}>
                                <svg width="20" height="14" viewBox="0 0 28 20" aria-hidden="true"><use href="#icon-youtube" /></svg><span>YouTube</span>
                            </button>
                        </div>
                    </fieldset>
                    <div className="field">
                        <label htmlFor="req-channel">Username</label>
                        <div className="row">
                            <input
                                id="req-channel"
                                type="text"
                                autoComplete="off"
                                placeholder={platform === "twitch" ? "e.g. ashveil" : "e.g. @ashveil"}
                                maxLength={60}
                                value={name}
                                onChange={(e) => {
                                    setName(e.target.value);
                                    setStatus(null);
                                }}
                            />
                            <button type="submit" className="btn-primary">Submit</button>
                        </div>
                    </div>
                    <div role="status" aria-live="polite">
                        {status && status.kind === "form-error" && <span className="form-error">{status.title}</span>}
                        {status && status.kind !== "form-error" && (
                            <div className={"result" + (status.kind === "checking" ? "" : " " + status.kind)}>
                                <span className={"ring" + (status.kind === "checking" ? " spin" : "")} aria-hidden="true">
                                    {{ checking: "", ok: "✓", exists: "!", bad: "✕" }[status.kind]}
                                </span>
                                <div>
                                    <span className="result-title">{status.title}</span>
                                    <span className="result-sub">{status.sub}</span>
                                </div>
                            </div>
                        )}
                    </div>
                </form>
            </div>
        </main>
    );
}
