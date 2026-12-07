import { Link } from "react-router-dom";

export default function Footer() {
    return (
        <footer className="footer">
            <div className="container">
                RuneStream is a fan project, not affiliated with or endorsed by Jagex. RuneScape is a trademark of Jagex Ltd. ·{" "}
                <Link to="/terms">Terms</Link> · <Link to="/privacy">Privacy &amp; cookies</Link>
            </div>
        </footer>
    );
}
