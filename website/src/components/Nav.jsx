import { useEffect, useRef, useState } from "react";
import { Link, NavLink } from "react-router-dom";
import { EBS_BASE, fetchMe } from "../lib/api.js";

export default function Nav() {
    const [user, setUser] = useState(null);
    const [signinOpen, setSigninOpen] = useState(false);
    const [accountOpen, setAccountOpen] = useState(false);
    const [menuOpen, setMenuOpen] = useState(false);
    const rootRef = useRef(null);

    useEffect(() => {
        fetchMe().then(setUser);
    }, []);

    useEffect(() => {
        function closeAll() {
            setSigninOpen(false);
            setAccountOpen(false);
            setMenuOpen(false);
        }
        function onDocClick(e) {
            if (rootRef.current && !rootRef.current.contains(e.target)) closeAll();
        }
        function onKeyDown(e) {
            if (e.key === "Escape") closeAll();
        }
        document.addEventListener("click", onDocClick);
        document.addEventListener("keydown", onKeyDown);
        return () => {
            document.removeEventListener("click", onDocClick);
            document.removeEventListener("keydown", onKeyDown);
        };
    }, []);

    function openSignin() {
        setAccountOpen(false);
        setMenuOpen(false);
        setSigninOpen((v) => !v);
    }

    function openAccount() {
        setSigninOpen(false);
        setMenuOpen(false);
        setAccountOpen((v) => !v);
    }

    function toggleMenu() {
        setSigninOpen(false);
        setAccountOpen(false);
        setMenuOpen((v) => !v);
    }

    const name = user && (user.name || (user.twitch && user.twitch.login) || (user.youtube && user.youtube.handle)) || "";
    const initial = name ? name.replace("@", "").charAt(0).toUpperCase() : "";

    return (
        <div className="nav-wrap" ref={rootRef}>
            <nav className="nav" aria-label="Main">
                <Link to="/" className="home-link" title="Home" aria-label="RuneStream home">
                    <svg width="24" height="24" viewBox="0 0 64 64" aria-hidden="true"><use href="#logo-mark" /></svg>
                    <span className="wordmark">RUNESTREAM</span>
                </Link>

                <div className={"nav-links" + (menuOpen ? " open" : "")} id="nav-links">
                    <NavLink to="/features">Features</NavLink>
                    <NavLink to="/setup">Setup</NavLink>
                    <NavLink to="/request">Request emotes</NavLink>
                    <a href="https://discord.gg/a28qpfy8ju" target="_blank" rel="noopener" className="nav-links-discord">
                        <svg width="15" height="15" viewBox="0 0 24 24" aria-hidden="true"><use href="#icon-discord" /></svg><span>Discord</span>
                    </a>
                </div>

                <div className="nav-right">
                    <a className="btn-source nav-discord" href="https://discord.gg/a28qpfy8ju" target="_blank" rel="noopener">
                        <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true"><use href="#icon-discord" /></svg><span>Discord</span>
                    </a>
                    <a className="btn-source" href="https://github.com/JonathanA1995/RuneStream" target="_blank" rel="noopener">
                        <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true"><use href="#icon-github" /></svg><span>Source</span>
                    </a>
                    {!user && (
                        <button type="button" className="btn-primary btn-sm" aria-expanded={signinOpen} aria-controls="signin-panel" onClick={openSignin}>
                            Sign in
                        </button>
                    )}
                    {user && (
                        <button type="button" className="avatar-btn" aria-label="Account menu" aria-expanded={accountOpen} aria-controls="account-menu" onClick={openAccount}>
                            <span className="avatar" aria-hidden="true">{initial}</span><span className="caret" aria-hidden="true">▾</span>
                        </button>
                    )}
                    <button type="button" className="menu-btn" aria-label="Menu" aria-expanded={menuOpen} aria-controls="nav-links" onClick={toggleMenu}>
                        <svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true"><path d="M3 5h14M3 10h14M3 15h14" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" /></svg>
                    </button>
                </div>

                {signinOpen && (
                    <div className="dropdown signin" id="signin-panel" role="dialog" aria-labelledby="signin-title" onClick={(e) => e.stopPropagation()}>
                        <button type="button" className="icon-btn dropdown-close" aria-label="Close" onClick={() => setSigninOpen(false)}>✕</button>
                        <svg width="36" height="36" viewBox="0 0 64 64" aria-hidden="true"><use href="#logo-mark" /></svg>
                        <h2 id="signin-title">Sign in to RuneStream</h2>
                        <div className="signin-buttons">
                            <a className="btn-twitch" href={EBS_BASE + "/auth/twitch"}>
                                <svg width="16" height="17" viewBox="0 0 22 24" aria-hidden="true"><path d="M3 0 L1 5 V21 H6 V24 H9 L12 21 H16 L21 16 V0 Z" fill="#FFFFFF" /><path d="M4 2 H19 V15 L15.5 18.5 H11 L8 21.5 V18.5 H4 Z" fill="#9146FF" /><path d="M10 6 H12 V12 H10 Z M15 6 H17 V12 H15 Z" fill="#FFFFFF" /></svg>
                                <span>Continue with Twitch</span>
                            </a>
                            <a className="btn-youtube" href={EBS_BASE + "/auth/youtube"}>
                                <svg width="22" height="16" viewBox="0 0 28 20" aria-hidden="true"><use href="#icon-youtube" /></svg>
                                <span>Continue with YouTube</span>
                            </a>
                        </div>
                        <p className="fine">By continuing you agree to our <Link to="/terms">terms</Link> and <Link to="/privacy">privacy policy</Link>.</p>
                    </div>
                )}

                {accountOpen && user && (
                    <div className="dropdown account" id="account-menu" onClick={(e) => e.stopPropagation()}>
                        <div className="account-head">
                            <span className="avatar avatar-lg" aria-hidden="true">{initial}</span>
                            <div><span className="account-name">{name}</span><span className="account-sub">RuneStream account</span></div>
                        </div>
                        <div className="divider" />
                        <p className="menu-label">CONNECTED ACCOUNTS</p>
                        <div className="connected-row">
                            <svg width="14" height="15" viewBox="0 0 22 24" aria-hidden="true"><use href="#icon-twitch" /></svg>
                            <span>{(user.twitch && user.twitch.login) || "Twitch"}</span>
                            {user.twitch ? <span className="connected">✓ Connected</span> : <a className="btn-connect" href={EBS_BASE + "/auth/twitch?link=1"}>Connect</a>}
                        </div>
                        <div className="connected-row">
                            <svg width="19" height="14" viewBox="0 0 28 20" aria-hidden="true"><use href="#icon-youtube" /></svg>
                            <span>{(user.youtube && user.youtube.handle) || "YouTube"}</span>
                            {user.youtube ? <span className="connected">✓ Connected</span> : <a className="btn-connect" href={EBS_BASE + "/auth/youtube?link=1"}>Connect</a>}
                        </div>
                        <div className="divider" />
                        <a className="menu-item" href="/dashboard/layout">Overlay layout</a>
                        <a className="menu-item" href="/dashboard/css">Custom CSS</a>
                        <div className="divider" />
                        <a className="menu-item muted" href={EBS_BASE + "/auth/logout"}>Sign out</a>
                    </div>
                )}
            </nav>
        </div>
    );
}
