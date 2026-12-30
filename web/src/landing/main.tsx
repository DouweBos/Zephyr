import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "../base.css";
import "./landing.css";
import "./science.css";
import "./tour.css";
import { Landing } from "./Landing";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <Landing />
  </StrictMode>,
);
