import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "../base.css";
import "./landing.css";
import "./science.css";
import { Science } from "./Science";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <Science />
  </StrictMode>,
);
