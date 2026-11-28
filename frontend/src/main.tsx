import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { RouterProvider } from "react-router-dom";
import { router } from "./app/router";
import { reloadForNewVersion } from "./lib/chunkReload";
import "./styles/globals.css";

// A tab opened before an upgrade asks for page scripts that no longer exist. Vite reports the
// failed preload here; reload once to pick up the new version. The route error screen covers
// the case where a reload already happened.
window.addEventListener("vite:preloadError", (event) => {
  if (reloadForNewVersion()) event.preventDefault();
});

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <RouterProvider router={router} />
  </StrictMode>,
);
