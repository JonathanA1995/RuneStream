import { Link } from "react-router-dom";
import useSeo from "../lib/useSeo.js";

export default function Home() {
    useSeo({
        title: "RuneStream – Stream chat, loadouts and overlays for RS3",
        description: "Free RS3 plugin: Twitch and YouTube chat inside RuneScape 3, plus a Twitch extension that shows viewers your inventory, gear and skills and lets them use Bits.",
        path: "/",
    });

    return (
        <>
            <header className="hero container">
                <div className="hero-text">
                    <h1>Stream chat, loadouts and overlays for RS3.</h1>
                    <p>RuneStream is a plugin that puts Twitch and YouTube chat in a panel next to your game, and pings you when someone you follow goes live. That part is for everyone.</p>
                    <p>If you stream, it can also put your loadout in a Twitch extension. An OBS browser-source overlay you style yourself is coming soon.</p>
                    <div><Link className="btn-primary" to="/setup">Setup</Link></div>
                    <span className="mono-note">Free · open source</span>
                </div>
                <figure className="shot">
                    <img src="/img/chat.gif" width="830" height="397" alt="The RuneStream chat window inside the RS3 client, showing formatted messages and emotes" />
                    <figcaption>Chat panel in the RS3 client.</figcaption>
                </figure>
            </header>
            <section className="container three-parts">
                <h2>Three parts, use what you need</h2>
                <ul>
                    <li><span>Chat and alerts</span><span>For everyone. Follow channels, get pinged, read chat in-game.</span></li>
                    <li><span>Twitch loadout extension</span><span>Viewers click through your gear and stats on stream.</span></li>
                    <li><span>OBS overlay <span className="mono-note">(coming soon)</span></span><span>Your in-game info as a browser source, styled your way.</span></li>
                </ul>
                <p><Link to="/features">More about each one</Link></p>
            </section>
        </>
    );
}
