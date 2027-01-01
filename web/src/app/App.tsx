import { type ComponentType, useEffect } from "react";
import { Loader2 } from "lucide-react";
import { rememberReturn, takeReturn, useSession } from "./auth/session";
import { navigate, useRoute } from "./lib/router";
import { allowedSignedOut, type RoutePattern } from "./lib/routes";
import { Shell } from "./shell/Shell";
import { Failure, OfflineOverlay } from "./shell/states";
import { useNetwork } from "./stores/network";
import { field, useProfile } from "./stores/profile";
import { useStrength } from "./stores/strength";
import { useCatalog } from "./stores/catalog";
import { useLiveRefresh } from "./stores/refresh";
import { SCREENS } from "./screens";
import { Onboarding } from "./screens/Onboarding";

function Spinner() {
  return (
    <main className="center" aria-busy="true">
      <Loader2 className="spin secondary" aria-label="Loading" />
    </main>
  );
}

/** Where a path should go instead, for who's signed in; null to show it. */
export function redirectFor(pattern: RoutePattern | null, path: string, signedIn: boolean): string | null {
  if (signedIn) {
    if (pattern === null) return "/today";
    if (pattern === "/sign-in") return takeReturn() ?? "/today";
    return null;
  }
  if (pattern === null || path === "/") return "/sample-plans";
  return allowedSignedOut(pattern) ? null : "/sign-in";
}

export function App() {
  const status = useSession((s) => s.status);
  const start = useSession((s) => s.start);
  const online = useNetwork((s) => s.online);
  const route = useRoute();
  const signedIn = status === "signedIn";
  const profile = useProfile((s) => s.profile);
  const profileError = useProfile((s) => s.error);
  const loadProfile = useProfile((s) => s.load);
  const loadCatalog = useCatalog((s) => s.load);

  useEffect(() => {
    void start();
    void loadCatalog();
  }, [start, loadCatalog]);

  useEffect(() => {
    if (signedIn) void loadProfile();
    else {
      useProfile.getState().reset();
      useStrength.getState().reset();
    }
  }, [signedIn, loadProfile]);

  useLiveRefresh(signedIn);

  const redirect = status === "loading" || status === "failed" ? null : redirectFor(route.pattern, route.path, signedIn);
  useEffect(() => {
    if (!redirect) return;
    if (redirect === "/sign-in" && route.pattern) rememberReturn(route.path + (route.query.size ? `?${route.query}` : ""));
    navigate(redirect, { replace: true });
  }, [redirect, route]);

  const overlay = online ? null : <OfflineOverlay />;

  if (status === "loading" || redirect) return <Spinner />;
  if (status === "failed") {
    return (
      <main className="center">
        <div className="narrow">
          <Failure message="Zephyr for web needs a connection to start." retry={() => window.location.reload()} />
        </div>
      </main>
    );
  }
  if (signedIn && !profile) {
    if (profileError) {
      return (
        <main className="center">
          <div className="narrow">
            <Failure message={profileError} retry={() => void loadProfile()} />
          </div>
        </main>
      );
    }
    return <Spinner />;
  }
  if (signedIn && (!field(profile, "onboarded", false) || route.pattern === "/onboarding")) {
    return (
      <>
        <div className="contents" inert={!online}>
          <Onboarding />
        </div>
        {overlay}
      </>
    );
  }
  const Screen: ComponentType = SCREENS[route.pattern!];
  // A ride fills the window and rides on through a dropped connection; only its upload needs one.
  if (route.pattern === "/ride/:routeId") return <Screen key={route.path} />;
  return (
    <>
      {/* Inert while offline, so nothing behind the overlay edits. */}
      <div className="contents" inert={!online}>
        <Shell>
          <Screen key={route.path} />
        </Shell>
      </div>
      {overlay}
    </>
  );
}
