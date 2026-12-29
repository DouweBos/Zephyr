import { useEffect, useRef } from "react";
import { Laptop, Smartphone } from "lucide-react";
import { useSession } from "../auth/session";
import { Page } from "../shell/states";

/** Clerk's sign-in in a card: Apple, Google, an email code, or username and password, as the apps offer. */
export function SignIn() {
  const node = useRef<HTMLDivElement>(null);
  const mount = useSession((s) => s.mountSignIn);
  const expired = useSession((s) => s.expired);
  const unavailable = useSession((s) => s.signInUnavailable);
  const returnTo = new URLSearchParams(window.location.search).get("return") ?? window.sessionStorage.getItem("zephyr.returnTo") ?? "/today";

  useEffect(() => (node.current ? mount(node.current, returnTo) : undefined), [mount, returnTo]);

  return (
    <Page title="Sign in" subtitle={expired ? "Your session expired. Sign in again to carry on where you were." : "Plan, review and edit your training from any browser."}>
      <section className="card">
        {unavailable ? (
          <p className="secondary">Sign-in couldn't load. Check your connection or content blocker, then reload the page.</p>
        ) : (
          <div ref={node} className="clerk-mount" />
        )}
      </section>
      <section className="card stack">
        <h2>Ride with Zephyr for Mac or the iPhone app</h2>
        <p className="secondary">The web plans; rides, the trainer and Zephyr Ride stay on your Mac and iPhone.</p>
        <ul className="devices">
          <li>
            <Laptop size={18} aria-hidden="true" /> Zephyr for Mac
          </li>
          <li>
            <Smartphone size={18} aria-hidden="true" /> Zephyr for iPhone
          </li>
        </ul>
      </section>
    </Page>
  );
}
