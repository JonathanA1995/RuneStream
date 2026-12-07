import { Link } from "react-router-dom";
import useSeo from "../lib/useSeo.js";

export default function Features() {
    useSeo({
        title: "Features – RuneStream – Stream chat, loadouts and overlays for RS3",
        description: "Chat and go-live alerts for everyone, a Twitch loadout extension viewers can click through, and an OBS overlay (coming soon).",
        path: "/features",
    });

    return (
        <main className="container main">
            <h1 className="page-title">Features</h1>
            <p className="lead">One plugin, three parts. Chat is for everyone; the other two are for streamers.</p>

            <section className="feature">
                <span className="kicker">FOR EVERYONE</span>
                <h2>Chat and go-live alerts</h2>
                <p>Add any Twitch or YouTube channel in the side panel. You get a notification in-game when it goes live, and its chat scrolls in a panel you can move and resize. You don't need to stream for any of this.</p>
                <p>Anyone can <Link to="/request">request a channel's emotes and badges</Link> so they show up in the panel.</p>
            </section>

            <section className="feature">
                <span className="kicker">FOR TWITCH STREAMERS</span>
                <h2>Twitch loadout extension</h2>
                <p>A Twitch extension that sits on your stream. Viewers click the stones on the left of the video to see your inventory, gear, skills and quests, updated live as you play. You choose which panels are shown.</p>
                <iframe className="demo-embed" src="/demo/index.html" title="Live demo of the RuneStream Twitch extension, cycling through its panels" loading="lazy" allow="autoplay" />
            </section>

            <section className="feature feature-split">
                <div>
                    <span className="kicker">COMING SOON</span>
                    <h2>Your own overlay in OBS</h2>
                    <p>The plan: the plugin serves your in-game info as a page you add to OBS as a browser source, styleable with your own CSS or HTML so it matches the rest of your scenes. Not built yet — the Twitch extension above is ready today.</p>
                </div>
            </section>
            <p className="after"><Link to="/setup">Set it up</Link></p>
        </main>
    );
}
