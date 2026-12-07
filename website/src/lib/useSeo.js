import { useEffect } from "react";

function upsertMeta(attr, key, content) {
    let el = document.head.querySelector(`meta[${attr}="${key}"]`);
    const created = !el;
    if (!el) {
        el = document.createElement("meta");
        el.setAttribute(attr, key);
        document.head.appendChild(el);
    }
    const prev = el.getAttribute("content");
    el.setAttribute("content", content);
    return () => {
        if (created) el.remove();
        else if (prev !== null) el.setAttribute("content", prev);
    };
}

function upsertCanonical(href) {
    let el = document.head.querySelector('link[rel="canonical"]');
    const created = !el;
    if (!el) {
        el = document.createElement("link");
        el.setAttribute("rel", "canonical");
        document.head.appendChild(el);
    }
    const prev = el.getAttribute("href");
    el.setAttribute("href", href);
    return () => {
        if (created) el.remove();
        else if (prev !== null) el.setAttribute("href", prev);
    };
}

// Updates document.title, <meta name="description"> and <link rel="canonical"> for the
// current route client-side, restoring the previous values on unmount. This is a real
// Googlebot sees it since it executes JS, but it's not as robust as having these baked
// into the initial HTML per route the way the old static /terms and /privacy pages did.
export default function useSeo({ title, description, path }) {
    useEffect(() => {
        const prevTitle = document.title;
        document.title = title;
        const undoDescription = description ? upsertMeta("name", "description", description) : null;
        const undoCanonical = path ? upsertCanonical("https://runestream.net" + path) : null;
        return () => {
            document.title = prevTitle;
            if (undoDescription) undoDescription();
            if (undoCanonical) undoCanonical();
        };
    }, [title, description, path]);
}
