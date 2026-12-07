import { Link } from "react-router-dom";
import useSeo from "../lib/useSeo.js";
import LegalLayout from "../components/LegalLayout.jsx";

const TOC = [
    { id: "the-service", label: "The service" },
    { id: "eula", label: "EULA" },
    { id: "no-warranty", label: "No warranty" },
    { id: "changes", label: "Changes" },
    { id: "trademarks", label: "Trademarks" },
    { id: "contact", label: "Contact" },
];

export default function Terms() {
    useSeo({
        title: "Terms of Service – RuneStream",
        description: "RuneStream's terms of service: the Jagex EULA, no-warranty terms, and trademarks.",
        path: "/terms",
    });

    return (
        <LegalLayout
            title="Terms of Service"
            lead="The terms RuneStream's plugin, Twitch extension and website run under."
            updated="7 December 2026"
            toc={TOC}
        >
            <section id="the-service"><h2>The service</h2>
                <p>RuneStream is a free, fan-made RS3 plugin, Twitch extension and website. It isn't a company or a paid product - there's no purchase, subscription or account required to use the plugin's chat and alert features. It's provided as-is, with no uptime or support guarantee, by a single developer in their spare time.</p></section>

            <section id="eula"><h2>EULA</h2>
                <p>This Plugin uses software licensed by Jagex to the developer under the terms of the Jagex End User Licence Agreement (EULA) found at <a href="https://legal.jagex.com/docs/terms/eula">https://legal.jagex.com/docs/terms/eula</a> (and all terms incorporated into it by reference). The development and any use of the Plugin is at all times subject to the Jagex EULA.</p></section>

            <section id="no-warranty"><h2>No warranty</h2>
                <p>RuneStream is provided "as is", without warranty of any kind. The developer isn't liable for lost time, lost Bits, lost streams, bans, or any other damage arising from using or being unable to use the plugin, extension or website. Use it at your own risk, same as any other third-party game plugin.</p></section>

            <section id="changes"><h2>Changes to these terms</h2>
                <p>These terms may change as the project changes. The date at the top of this page is the last update. Continuing to use RuneStream after a change means you accept the updated terms.</p></section>

            <section id="trademarks"><h2>Trademarks</h2>
                <p>RuneStream is a fan project, not affiliated with or endorsed by Jagex. RuneScape is a trademark of Jagex Ltd. Twitch and YouTube are trademarks of their respective owners.</p></section>

            <section id="contact"><h2>Contact</h2>
                <p>Questions about these terms: <code>info@runestream.net</code>, or RuneStream's channel in the RuneScape Plugin Portal Discord: <a href="https://discord.gg/a28qpfy8ju">discord.gg/a28qpfy8ju</a>. See also the <Link to="/privacy">privacy policy</Link>.</p></section>
        </LegalLayout>
    );
}
