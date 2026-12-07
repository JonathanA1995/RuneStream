import { Link } from "react-router-dom";
import useSeo from "../lib/useSeo.js";
import LegalLayout from "../components/LegalLayout.jsx";

const TOC = [
    { id: "contact", label: "Contact" },
    { id: "what-we-collect", label: "What we collect" },
    { id: "how-we-use-it", label: "How we use it" },
    { id: "permissions", label: "Permissions" },
    { id: "where-processed", label: "Where it's processed" },
    { id: "security", label: "Security & retention" },
    { id: "childrens-privacy", label: "Children's privacy" },
    { id: "cookies", label: "Cookies" },
    { id: "your-rights", label: "Your rights" },
    { id: "feedback", label: "Feedback" },
    { id: "changes", label: "Changes" },
];

export default function Privacy() {
    useSeo({
        title: "Privacy Policy – RuneStream",
        description: "What RuneStream's plugin, Twitch extension and website do with your data, and the permissions the plugin asks for.",
        path: "/privacy",
    });

    return (
        <LegalLayout
            title="Privacy Policy"
            lead="What RuneStream's plugin, Twitch extension and website do with your data, and the permissions the plugin asks for."
            updated="7 December 2026"
            toc={TOC}
        >
            <section id="contact"><h2>Contact</h2>
                <p>The contact email for RuneStream is <code>info@runestream.net</code>. Use it for questions about this page and for any data rights request.</p></section>

            <section id="what-we-collect"><h2>What we collect</h2>
                <p>RuneStream uses the following information:</p>
                <ul>
                    <li>The Twitch and YouTube channels you choose to follow</li>
                    <li>If you stream with the Twitch extension or OBS overlay: your character name, worn equipment, inventory, money pouch, skills and quest progress</li>
                    <li>If you use the Twitch extension: the token you paste into the plugin settings</li>
                    <li>If you sign in on this website: your Twitch and/or YouTube account name and ID</li>
                </ul></section>

            <section id="how-we-use-it"><h2>How we use it</h2>
                <p>Channel names are sent to Twitch and YouTube to check live status and load chat. Their own privacy policies apply to that: <a href="https://www.twitch.tv/p/legal/privacy-notice/">Twitch</a>, <a href="https://policies.google.com/privacy">Google/YouTube</a>.</p>
                <p>Game information is used only to show your loadout to your own viewers through the Twitch extension or your own OBS overlay. It isn't sold, shared with advertisers, or used for anything else.</p></section>

            <section id="permissions"><h2>Permissions</h2>
                <h3>HttpAccess</h3>
                <p>RuneStream requests the HttpAccess permission for the Twitch API, the YouTube API, and RuneStream's own relay server at <code>api.runestream.net</code>. It's used to check whether the channels you follow are live and to load their chat. If you turn on the Twitch loadout extension or the OBS overlay, it's also used to send your equipment, inventory, skills and quest progress to <code>api.runestream.net</code>, where they're shown to your viewers.</p></section>

            <section id="where-processed"><h2>Where your data is processed</h2>
                <p>Game information for the extension and overlay is sent to <code>api.runestream.net</code>, which is hosted in the United States. The United States is not in the UK, EU or EEA and is not covered by a general UK adequacy regulation, so data sent there doesn't automatically receive the same legal protection it would within the UK, EU or EEA. The developer's privacy notice is this page; the rights described below apply regardless of where the server is located.</p></section>

            <section id="security"><h2>Security and retention</h2>
                <p>The server secures this data with HTTPS only, and per-streamer OAuth tokens that are never exposed to viewers. Bits transactions are verified against Twitch's own signed transaction receipts before any effect is triggered. The data can be accessed by the developer, on the server it runs on.</p>
                <p>Game information (equipment, inventory, skills, quest progress) is held in memory only and is overwritten on the next update; it is not written to disk and does not survive a server restart. OAuth tokens are kept until you disconnect the extension or sign out. Game information is not stored by the plugin between sessions. Plugin settings, such as the channels you follow, your overlay options and your Twitch token, are stored within the plugin between sessions.</p></section>

            <section id="childrens-privacy"><h2>Children's privacy</h2>
                <p>RuneStream is not directed at children under 13, and we don't knowingly collect personal information from anyone under 13. If you believe a child has provided us with personal information, contact the email above and it will be removed.</p></section>

            <section id="cookies"><h2>Cookies</h2>
                <p>This website only sets the cookie needed to keep you signed in, and doesn't use analytics or tracking. The Twitch extension runs inside Twitch, so Twitch's own cookie policy applies there.</p></section>

            <section id="your-rights"><h2>Your rights</h2>
                <p>You can ask to see, correct or delete any data held about you. Send all data rights requests to the email address in Contact above.</p></section>

            <section id="feedback"><h2>Feedback and collaboration</h2>
                <p>Send feedback in RuneStream's channel in the RuneScape Plugin Portal Discord: <a href="https://discord.gg/a28qpfy8ju">discord.gg/a28qpfy8ju</a>. If you want to help build the plugin, say so in that channel or email the address above.</p></section>

            <section id="changes"><h2>Changes to this policy</h2>
                <p>This policy may change as the project changes. The date at the top of this page is the last update. See also the <Link to="/terms">terms of service</Link>.</p></section>
        </LegalLayout>
    );
}
