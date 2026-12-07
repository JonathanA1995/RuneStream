export default function SaveBar({ dirty, saving, message, cls, onSave }) {
    return (
        <div className="savebar">
            <button type="button" className="btn" id="save" disabled={!dirty || saving} onClick={onSave}>
                {saving ? "Saving…" : "Save changes"}
            </button>
            <span role="status" className={"hint " + (cls || (dirty ? "save-dirty" : ""))}>
                {message || (dirty ? "You have unsaved changes." : "All changes saved.")}
            </span>
        </div>
    );
}
