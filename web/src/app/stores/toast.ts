import { create } from "zustand";

export type ToastTone = "neutral" | "success" | "warning" | "danger";

interface Toast {
  id: number;
  text: string;
  tone: ToastTone;
}

interface ToastState {
  toast: Toast | null;
  show: (text: string, tone?: ToastTone) => void;
  dismiss: () => void;
}

const TOAST_MS = 3000;
let timer: ReturnType<typeof setTimeout> | undefined;
let nextId = 1;

/** One toast at a time over the bottom edge, for three seconds after an action. */
export const useToast = create<ToastState>((set) => ({
  toast: null,
  show: (text, tone = "neutral") => {
    clearTimeout(timer);
    set({ toast: { id: nextId++, text, tone } });
    timer = setTimeout(() => set({ toast: null }), TOAST_MS);
  },
  dismiss: () => {
    clearTimeout(timer);
    set({ toast: null });
  },
}));

export const toast = (text: string, tone?: ToastTone) => useToast.getState().show(text, tone);
