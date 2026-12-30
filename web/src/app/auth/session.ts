// Who's signed in: Clerk in production, or on localhost a dev token the backend's ZEPHYR_DEV_JWKS verifies.
import type { Config } from "@zephyr/api";
import { create } from "zustand";
import { api, configureApi } from "../lib/api";
import { capture } from "../lib/telemetry";
import { type ClerkJs, loadClerk } from "./clerk";

export type SessionStatus = "loading" | "signedOut" | "signedIn" | "failed";

export interface Account {
  name: string;
  email: string | null;
  imageUrl?: string;
}

interface SessionState {
  status: SessionStatus;
  account: Account | null;
  config: Config | null;
  /** The token stopped working mid-session; sign-in returns to where the rider was. */
  expired: boolean;
  /** Clerk didn't load (blocked, or a host it doesn't serve): browsing still works, signing in doesn't. */
  signInUnavailable: boolean;
  start: () => Promise<void>;
  signOut: () => Promise<void>;
  mountSignIn: (node: HTMLDivElement, returnTo: string) => () => void;
}

let clerk: ClerkJs | null = null;
const DEV_TOKEN_KEY = "zephyr.devToken";
const RETURN_KEY = "zephyr.returnTo";

/** Dev builds only (compiled out of production): `?devToken=` or local storage, signed by `npm run dev-token`. */
function devToken(): string | null {
  if (!import.meta.env.DEV) return null;
  const fromQuery = new URLSearchParams(window.location.search).get("devToken");
  if (fromQuery) window.localStorage.setItem(DEV_TOKEN_KEY, fromQuery);
  return window.localStorage.getItem(DEV_TOKEN_KEY);
}

function accountFrom(c: ClerkJs): Account | null {
  const u = c.user;
  if (!u) return null;
  return {
    name: u.fullName || u.firstName || u.username || "Rider",
    email: u.primaryEmailAddress?.emailAddress ?? null,
    ...(u.imageUrl ? { imageUrl: u.imageUrl } : {}),
  };
}

/** Where to go after signing in, kept across Clerk's redirects. */
const NO_PROVIDERS: Config["providers"] = [];
/** The providers the backend offers, the same array until the config changes (a fresh `[]` would re-render forever). */
export const selectProviders = (s: { config: Config | null }) => s.config?.providers ?? NO_PROVIDERS;

export function rememberReturn(path: string): void {
  window.sessionStorage.setItem(RETURN_KEY, path);
}

export function takeReturn(): string | null {
  const path = window.sessionStorage.getItem(RETURN_KEY);
  window.sessionStorage.removeItem(RETURN_KEY);
  return path;
}

export const useSession = create<SessionState>((set, get) => ({
  status: "loading",
  account: null,
  config: null,
  expired: false,
  signInUnavailable: false,
  start: async () => {
    configureApi({
      token: async () => devToken() ?? (await clerk?.session?.getToken()) ?? null,
      unauthorized: () => {
        if (get().status === "signedIn") set({ status: "signedOut", account: null, expired: true });
      },
    });
    let config: Config;
    try {
      config = await api<Config>("/config", { auth: false });
    } catch {
      set({ status: "failed" });
      return;
    }
    set({ config });
    if (devToken()) {
      set({ status: "signedIn", account: { name: "Dev rider", email: null } });
      return;
    }
    if (!config.clerkPublishableKey) {
      set({ status: "signedOut" });
      return;
    }
    try {
      clerk = await loadClerk(config.clerkPublishableKey);
    } catch {
      set({ status: "signedOut", signInUnavailable: true });
      return;
    }
    const sync = () => {
      const account = accountFrom(clerk!);
      const was = get().status;
      set({ status: account ? "signedIn" : "signedOut", account, ...(account ? { expired: false } : {}) });
      if (account && was === "signedOut") capture("signed_in");
    };
    set({ status: clerk.user ? "signedIn" : "signedOut", account: accountFrom(clerk) });
    clerk.addListener(sync);
  },
  signOut: async () => {
    if (import.meta.env.DEV) window.localStorage.removeItem(DEV_TOKEN_KEY);
    await clerk?.signOut();
    set({ status: "signedOut", account: null, expired: false });
  },
  mountSignIn: (node, returnTo) => {
    rememberReturn(returnTo);
    if (!clerk) return () => {};
    const url = `${window.location.origin}/app${returnTo}`;
    try {
      clerk.mountSignIn(node, { routing: "virtual", forceRedirectUrl: url, signUpForceRedirectUrl: url });
    } catch {
      // Clerk loaded but its components didn't (a host its instance doesn't serve, or a blocker).
      set({ signInUnavailable: true });
      return () => {};
    }
    return () => clerk?.unmountSignIn(node);
  },
}));
