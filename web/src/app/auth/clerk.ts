// Clerk JS from the instance's frontend API at one pinned version with Subresource Integrity, as Argus's web client
// loads it: a changed bundle fails to load instead of running.

/** Bump both together: the hash is of `dist/clerk.browser.js` in this npm version. */
export const CLERK_JS_VERSION = "5.128.1";
export const CLERK_JS_INTEGRITY = "sha384-GpRJv2HyaO/k/gGXDuz7JGje1Fi8IlJziMrg39G2mi5Bw6Foi6mBC3iIxYVDsLmA";

export interface ClerkUser {
  fullName?: string | null;
  firstName?: string | null;
  username?: string | null;
  primaryEmailAddress?: { emailAddress: string } | null;
  imageUrl?: string;
}

export interface ClerkJs {
  load: (options?: Record<string, unknown>) => Promise<void>;
  user: ClerkUser | null | undefined;
  session: { getToken: (opts?: { skipCache?: boolean }) => Promise<string | null> } | null | undefined;
  mountSignIn: (node: HTMLDivElement, props?: Record<string, unknown>) => void;
  unmountSignIn: (node: HTMLDivElement) => void;
  addListener: (cb: (resources: { user?: ClerkUser | null }) => void) => () => void;
  signOut: () => Promise<void>;
}

declare global {
  interface Window {
    Clerk?: ClerkJs;
  }
}

/** `pk_live_<base64("clerk.example.com$")>` → `https://clerk.example.com`. */
export function frontendApiFromKey(key: string): string {
  const encoded = key.split("_")[2] ?? "";
  const host = atob(encoded).replace(/\$$/, "");
  return `https://${host}`;
}

export function clerkScriptUrl(frontendApi: string): string {
  return `${frontendApi.replace(/\/+$/, "")}/npm/@clerk/clerk-js@${CLERK_JS_VERSION}/dist/clerk.browser.js`;
}

/** Zephyr's tokens as Clerk appearance: variables must be literal colours, so they're read from the page. */
function appearance(): Record<string, unknown> {
  const style = getComputedStyle(document.documentElement);
  const read = (name: string) => style.getPropertyValue(name).trim();
  return {
    variables: {
      colorPrimary: read("--accent"),
      colorTextOnPrimaryBackground: read("--on-accent"),
      colorDanger: read("--danger"),
      colorSuccess: read("--success"),
      colorWarning: read("--warning"),
      colorNeutral: read("--text-primary"),
      colorBackground: read("--surface"),
      colorText: read("--text-primary"),
      colorTextSecondary: read("--text-secondary"),
      colorInputBackground: read("--background"),
      colorInputText: read("--text-primary"),
      borderRadius: "10px",
    },
    elements: {
      rootBox: { width: "100%" },
      cardBox: { width: "100%", maxWidth: "none", boxShadow: "none", border: "none", background: "transparent" },
      card: { background: "transparent", boxShadow: "none", border: "none", padding: "8px 0" },
    },
  };
}

export async function loadClerk(publishableKey: string): Promise<ClerkJs> {
  await new Promise<void>((resolve, reject) => {
    const script = document.createElement("script");
    script.src = clerkScriptUrl(frontendApiFromKey(publishableKey));
    script.integrity = CLERK_JS_INTEGRITY;
    script.crossOrigin = "anonymous";
    script.async = true;
    script.dataset.clerkPublishableKey = publishableKey;
    script.onload = () => resolve();
    script.onerror = () => reject(new Error("clerk"));
    document.head.appendChild(script);
  });
  const clerk = window.Clerk;
  if (!clerk) throw new Error("clerk");
  await clerk.load({
    appearance: appearance(),
    telemetry: false,
    localization: { signIn: { start: { titleCombined: "Sign in to Zephyr", subtitleCombined: "The account you use on your Mac or iPhone." } } },
  });
  return clerk;
}
