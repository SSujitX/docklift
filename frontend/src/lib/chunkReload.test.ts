import { describe, expect, test } from "bun:test";
import { isChunkLoadError, reloadedRecently } from "./chunkReload";

describe("isChunkLoadError", () => {
  test("matches failed lazy imports in each browser wording", () => {
    expect(isChunkLoadError(new TypeError("Failed to fetch dynamically imported module: https://x/assets/Dashboard-abc.js"))).toBe(true);
    expect(isChunkLoadError(new TypeError("error loading dynamically imported module: https://x/a.js"))).toBe(true);
    expect(isChunkLoadError(new TypeError("Importing a module script failed."))).toBe(true);
    expect(isChunkLoadError(new Error("Unable to preload CSS for /assets/a.css"))).toBe(true);
    expect(isChunkLoadError("Failed to fetch dynamically imported module: /a.js")).toBe(true);
    expect(isChunkLoadError({ message: "Failed to fetch dynamically imported module: /a.js" })).toBe(true);
  });

  test("ignores other errors", () => {
    expect(isChunkLoadError(new TypeError("Failed to fetch"))).toBe(false);
    expect(isChunkLoadError(new Error("Cannot read properties of undefined"))).toBe(false);
    expect(isChunkLoadError(null)).toBe(false);
    expect(isChunkLoadError(undefined)).toBe(false);
    expect(isChunkLoadError({ status: 404 })).toBe(false);
  });
});

describe("reloadedRecently", () => {
  test("only inside the window", () => {
    expect(reloadedRecently(100_000, null)).toBe(false);
    expect(reloadedRecently(100_000, "garbage")).toBe(false);
    expect(reloadedRecently(100_000, "95000")).toBe(true);
    expect(reloadedRecently(100_000, "60000")).toBe(false);
  });
});
