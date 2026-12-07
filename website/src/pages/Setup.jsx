import useSeo from "../lib/useSeo.js";

export default function Setup() {
    useSeo({
        title: "Setup – RuneStream – Stream chat, loadouts and overlays for RS3",
        description: "How to set up the RuneStream Twitch loadout extension on your stream.",
        path: "/setup",
    });

    return (
        <main className="container main">
            <h1 className="page-title">Setup</h1>
            <p className="lead">Chat and alerts need no setup: install the plugin and add channels in the side panel. The steps below are for the Twitch loadout extension. The OBS overlay is coming soon.</p>
            <ol className="steps">
                <li>Install RuneStream from the Plugin Hub.</li>
                <li>On Twitch, open <b>Creator Dashboard → Extensions</b>, add RuneStream and set it as Overlay 1.</li>
                <li>Open the extension's Configure page and copy the token from the Connection section.</li>
                <li>Paste it into the plugin settings. The side panel should say <code>Connected</code>.</li>
                <li>Log in to RS3. Your loadout shows up on stream within a few seconds.</li>
            </ol>
        </main>
    );
}
