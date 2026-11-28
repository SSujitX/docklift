// After an upgrade the server has new, differently named script files. A tab that was opened
// before the upgrade still asks for the old ones when it loads a page for the first time, and
// the import fails. One reload picks up the new version.

const RELOAD_KEY = "docklift_chunk_reload_at";
/** A second failure within this window is not retried: the file is really missing. */
const RELOAD_WINDOW_MS = 30_000;

const CHUNK_ERROR =
  /failed to fetch dynamically imported module|error loading dynamically imported module|importing a module script failed|unable to preload css/i;

/** True when `error` is a failed lazy import of a page script (or its stylesheet). */
export function isChunkLoadError(error: unknown): boolean {
  const message =
    error instanceof Error
      ? error.message
      : typeof error === "string"
        ? error
        : typeof (error as { message?: unknown } | null)?.message === "string"
          ? (error as { message: string }).message
          : "";
  return CHUNK_ERROR.test(message);
}

/** True when a reload for this reason happened less than `RELOAD_WINDOW_MS` ago. */
export function reloadedRecently(now: number, stored: string | null): boolean {
  const at = Number(stored);
  return Number.isFinite(at) && at > 0 && now - at < RELOAD_WINDOW_MS;
}

/**
 * Reload the page to pick up the new version, at most once per window so a file that is really
 * missing cannot cause a reload loop. Returns false when it did not reload.
 */
export function reloadForNewVersion(): boolean {
  let stored: string | null = null;
  try {
    stored = sessionStorage.getItem(RELOAD_KEY);
  } catch {
    return false;
  }
  if (reloadedRecently(Date.now(), stored)) return false;
  try {
    sessionStorage.setItem(RELOAD_KEY, String(Date.now()));
  } catch {
    return false;
  }
  window.location.reload();
  return true;
}
