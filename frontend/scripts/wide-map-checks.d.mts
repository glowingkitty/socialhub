import type { Locator, Page } from "@playwright/test";

export const mapSections: readonly ["events", "spaces", "posts", "people"];
export const mapWidths: readonly [1366, 1920, 2560];
export function checkMapSurface(canvas: Locator, width: number, theme: "light" | "dark"): Promise<void>;
export function switchMapTheme(page: Page, theme: "light" | "dark"): Promise<void>;
export function runWideMapChecks(
  page: Page,
  section: typeof mapSections[number],
  base: string,
  capture: (section: string, width: number, theme: "light" | "dark") => Promise<void>,
): Promise<void>;
