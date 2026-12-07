export default function LegalLayout({ title, lead, updated, toc, children }) {
    return (
        <main className="container legal">
            <h1 className="page-title">{title}</h1>
            <p className="lead-sm">{lead}</p>
            <p className="mono-note">Last updated <b>{updated}</b></p>

            <div className="legal-layout">
                <nav className="legal-toc" aria-label="Sections on this page">
                    <p>On this page</p>
                    <ol>
                        {toc.map((item) => (
                            <li key={item.id}><a href={"#" + item.id}>{item.label}</a></li>
                        ))}
                    </ol>
                </nav>

                <div className="legal-content">{children}</div>
            </div>
        </main>
    );
}
