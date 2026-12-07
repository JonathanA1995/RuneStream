export default function QuestsPanel({ quests, questsTotal }) {
    quests = quests || [];
    let finished = 0;
    let started = 0;
    quests.forEach((quest) => {
        if (quest.finished) {
            finished += 1;
        } else if (quest.started) {
            started += 1;
        }
    });
    const total = typeof questsTotal === "number" && questsTotal > 0 ? questsTotal : quests.length;
    const todo = Math.max(0, total - finished - started);

    if (total === 0) {
        return (
            <div className="tab-panel">
                <div className="empty-note">No quest data yet.</div>
            </div>
        );
    }

    return (
        <div className="tab-panel">
            <div className="quest-bar" role="img" aria-label={finished + " of " + total + " quests completed"}>
                <div className="done" style={{ width: (finished / total) * 100 + "%" }} />
                <div className="started" style={{ width: (started / total) * 100 + "%" }} />
            </div>
            {[
                ["done", "Completed", finished],
                ["started", "In progress", started],
                ["todo", "Not started", todo],
            ].map(([cls, label, value]) => (
                <div key={cls} className="quest-row">
                    <span className={"swatch " + cls} />
                    <span>{label}</span>
                    <span className="value">{value}</span>
                </div>
            ))}
        </div>
    );
}
