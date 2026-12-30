import { CheckCircle2, CircleAlert, Info, TriangleAlert } from "lucide-react";
import { useToast } from "../stores/toast";

const ICONS = { neutral: Info, success: CheckCircle2, warning: TriangleAlert, danger: CircleAlert };

export function Toasts() {
  const toast = useToast((s) => s.toast);
  const dismiss = useToast((s) => s.dismiss);
  return (
    <div className="toast-region" role="status" aria-live="polite">
      {toast ? (
        <button key={toast.id} type="button" className={`toast tone-${toast.tone}`} onClick={dismiss}>
          {(() => {
            const Icon = ICONS[toast.tone];
            return <Icon size={18} aria-hidden="true" />;
          })()}
          <span>{toast.text}</span>
        </button>
      ) : null}
    </div>
  );
}
