export default function Switch({ id, checked, disabled, onChange }) {
    return (
        <span className="sw">
            <input
                type="checkbox"
                role="switch"
                id={id}
                checked={checked}
                disabled={!!disabled}
                onChange={(e) => onChange(e.target.checked)}
            />
            <span />
        </span>
    );
}
