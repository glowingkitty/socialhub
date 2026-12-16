import type { Page } from "@playwright/test";

export function seedLongChat(page: Page, withTargets?: boolean, base?: string, beforeReload?: (page: Page) => Promise<void>, unreadFrom?: number, length?: number): Promise<void>;
