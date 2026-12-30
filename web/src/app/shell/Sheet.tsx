import { type ReactNode, useEffect, useRef } from "react";
import { X } from "lucide-react";

/** A bottom sheet on a phone, a centred dialog from 900 px; Escape and the backdrop close it. */
export function Sheet({ title, onClose, children, actions }: { title: string; onClose: () => void; children: ReactNode; actions?: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current;
    if (dialog && !dialog.open) dialog.showModal?.();
    return () => dialog?.close?.();
  }, []);
  return (
    <dialog
      ref={ref}
      className="sheet"
      aria-label={title}
      onCancel={(e) => {
        e.preventDefault();
        onClose();
      }}
      onClick={(e) => {
        if (e.target === ref.current) onClose();
      }}
    >
      <header className="sheet-header">
        <h2>{title}</h2>
        <div className="sheet-actions">
          {actions}
          <button type="button" className="icon-button" onClick={onClose} aria-label="Close">
            <X size={18} aria-hidden="true" />
          </button>
        </div>
      </header>
      <div className="sheet-body">{children}</div>
    </dialog>
  );
}
