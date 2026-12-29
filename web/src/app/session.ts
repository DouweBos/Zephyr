import { create } from "zustand";

export type SessionStatus = "loading" | "signedOut" | "signedIn";

interface SessionState {
  status: SessionStatus;
  /** Clerk isn't wired in yet, so the scaffold settles signed out. */
  settle: () => void;
}

export const useSession = create<SessionState>((set) => ({
  status: "loading",
  settle: () => set({ status: "signedOut" }),
}));
