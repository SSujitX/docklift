// Shown when a route fails to load or render. The common case is a tab left open across an
// upgrade: its page scripts no longer exist on the server, so it reloads once on its own.

import { useEffect, useState } from "react";
import { useRouteError } from "react-router-dom";
import { isChunkLoadError, reloadForNewVersion } from "@/lib/chunkReload";

export function RouteError() {
  const error = useRouteError();
  const outdated = isChunkLoadError(error);
  // True while the automatic reload is on its way; avoids flashing the message first.
  const [reloading, setReloading] = useState(outdated);

  useEffect(() => {
    if (!outdated) return;
    if (!reloadForNewVersion()) setReloading(false);
  }, [outdated]);

  if (reloading) return null;

  const detail =
    error instanceof Error ? error.message : typeof error === "string" ? error : "";

  return (
    <div className="flex min-h-screen items-center justify-center bg-background p-6 text-foreground">
      <div className="w-full max-w-md rounded-lg border border-border bg-card p-6">
        <h1 className="text-[17px] font-semibold">
          {outdated ? "Docklift was updated" : "Something went wrong"}
        </h1>
        <p className="mt-1.5 text-[13.5px] leading-6 text-muted-foreground">
          {outdated
            ? "This tab is running an older version of the dashboard. Reload to get the new one."
            : "This page could not be shown. Reloading usually fixes it."}
        </p>
        {!outdated && detail && (
          <pre className="mt-3 max-h-32 overflow-auto rounded-md border border-border bg-secondary p-2.5 font-mono text-xs whitespace-pre-wrap text-muted-foreground">
            {detail}
          </pre>
        )}
        <div className="mt-5 flex gap-2">
          <button
            type="button"
            onClick={() => window.location.reload()}
            className="h-9 rounded-md bg-brand px-3.5 text-[13.5px] font-medium text-brand-foreground transition-colors duration-150 hover:bg-brand/90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
          >
            Reload
          </button>
          {!outdated && (
            <a
              href="/"
              className="flex h-9 items-center rounded-md border border-border px-3.5 text-[13.5px] font-medium transition-colors duration-150 hover:bg-secondary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
            >
              Go to projects
            </a>
          )}
        </div>
      </div>
    </div>
  );
}
