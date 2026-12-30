import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "../base.css";
import "./app.css";
import { App } from "./App";
import { applyAppearance } from "./lib/appearance";
import { startTelemetry } from "./lib/telemetry";

applyAppearance();
startTelemetry();

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
