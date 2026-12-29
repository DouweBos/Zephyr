import { useEffect } from "react";
import { Loader2 } from "lucide-react";
import { useSession } from "./session";
import { SignedOut } from "./SignedOut";

export function App() {
  const status = useSession((s) => s.status);
  const settle = useSession((s) => s.settle);

  useEffect(() => settle(), [settle]);

  if (status === "loading") {
    return (
      <main className="center" aria-busy="true">
        <Loader2 className="spin secondary" aria-label="Loading" />
      </main>
    );
  }
  return <SignedOut />;
}
