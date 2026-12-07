export default function Connection({ connection }) {
    const dotClass = connection === null ? "dot" : connection.connected ? "dot ok" : connection.error ? "dot bad" : "dot";
    const text = connection === null
        ? "Checking…"
        : connection.error
            ? "Couldn't reach RuneStream. Refresh to try again."
            : connection.connected
                ? "Plugin connected" + (connection.characterName ? " · last update from " + connection.characterName + " " + connection.lastSeenSeconds + "s ago" : "")
                : "Plugin not connected yet. Open the RuneStream plugin's settings in RS3 and click Connect to Twitch.";

    return (
        <section aria-labelledby="h-conn">
            <h2 id="h-conn">Connection</h2>
            <div className="card pad">
                <div className="conn-status">
                    <span className={dotClass} aria-hidden="true" />
                    <span>{text}</span>
                </div>
                <span className="hint">Connect from the RuneStream plugin's settings panel in RS3 (look for "Connect to Twitch").</span>
            </div>
        </section>
    );
}
