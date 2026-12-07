import { MAX_LEVEL, SPRITES, skillName, wikiDetailUrl } from "./itemDisplay";

export default function SkillsPanel({ skills, combatLevel, questPoints }) {
    const sorted = (skills || []).slice().sort((a, b) => a.skill_id - b.skill_id);

    if (sorted.length === 0) {
        return (
            <div className="tab-panel">
                <div className="empty-note">No skills yet.</div>
            </div>
        );
    }

    const total = sorted.reduce((sum, skill) => sum + skill.level, 0);

    return (
        <div className="tab-panel">
            <div className="skill-grid">
                {sorted.map((skill) => {
                    const name = skillName(skill.skill_id);
                    return (
                        <div key={skill.skill_id} className={skill.level >= MAX_LEVEL ? "skill-row maxed" : "skill-row"}>
                            <img
                                className="skill-icon"
                                src={wikiDetailUrl(name)}
                                alt=""
                                onError={(e) => {
                                    e.target.style.visibility = "hidden";
                                }}
                            />
                            <span className="skill-name">{name}</span>
                            <span className="level">{skill.level}</span>
                        </div>
                    );
                })}
            </div>
            <div className="stat-row">
                <div className="stat" title="Total level">
                    <img className="stat-icon" src={SPRITES + "icon_skills.png"} alt="" />
                    <span className="value">{total.toLocaleString()}</span>
                </div>
                <div className="stat" title="Combat level">
                    <img className="stat-icon" src={SPRITES + "icon_combat.png"} alt="" />
                    <span className="value">{(combatLevel || 0).toLocaleString()}</span>
                </div>
                <div className="stat" title="Quest points">
                    <img className="stat-icon" src={SPRITES + "icon_quests.png"} alt="" />
                    <span className="value">{(questPoints || 0).toLocaleString()}</span>
                </div>
            </div>
        </div>
    );
}
