export type ProfilePlatform = "instagram" | "tiktok";
export type Square = { x: number; y: number; size: number };
export type ProfileScreenshot = { name: string; handle: string; lines: string[]; crop?: Square };

export function profileHandle(value: string) {
  const handle = value.trim().replace(/^@/, "").toLowerCase();
  return /^[a-z0-9._]{1,30}$/.test(handle) && /[a-z0-9]/.test(handle) ? handle : "";
}

export function profileLink(platform: ProfilePlatform, handle: string) {
  return platform === "instagram" ? `https://www.instagram.com/${handle}/` : `https://www.tiktok.com/@${handle}`;
}

export function constrainSquare(crop: Square, width: number, height: number): Square {
  const size = Math.max(1, Math.min(crop.size, width, height));
  return {
    x: Math.max(size / 2, Math.min(crop.x, width - size / 2)),
    y: Math.max(size / 2, Math.min(crop.y, height - size / 2)),
    size,
  };
}
