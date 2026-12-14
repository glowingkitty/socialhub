import type { LinkPreview } from "./types";

export function standaloneChatLink(text: string): URL | undefined {
  const value = text.trim();
  if (!/^(?:https?:\/\/|www\.)\S+$/i.test(value) || new TextEncoder().encode(value).length > 2048) return;
  const url = URL.parse(/^www\./i.test(value) ? `https://${value}` : value);
  if (url?.hostname && !url.username && !url.password) return url;
}

export function canFetchLinkPreview(url: URL) {
  const host = url.hostname.replace(/\.$/, "");
  return url.protocol === "https:" && !url.port && !url.username && !url.password &&
    /\.[a-z][a-z0-9-]*$/i.test(host) && !/\.(?:localhost|local|internal|onion|home\.arpa)$/i.test(host);
}

async function previewBytes(url: URL, max: number, contentType: RegExp, signal: AbortSignal) {
  if (!canFetchLinkPreview(url)) return;
  const response = await fetch(url.href, { credentials: "omit", redirect: "error", referrerPolicy: "no-referrer", signal });
  const mime = response.headers.get("content-type")?.split(";", 1)[0].trim();
  const reader = response.body?.getReader();
  if (!reader) return;
  try {
    if (!response.ok || !mime || !contentType.test(mime) || Number(response.headers.get("content-length")) > max) return;
    const data = new Uint8Array(max);
    let length = 0;
    for (;;) {
      const { value, done } = await reader.read();
      if (done) return new Blob([data.subarray(0, length)], { type: mime });
      if (length + value.length > max) return;
      data.set(value, length);
      length += value.length;
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
}

async function thumbnail(blob: Blob): Promise<string | undefined> {
  const bitmap = await createImageBitmap(blob);
  try {
    const scale = Math.min(1, 160 / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    ctx.fillStyle = "#fff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    for (const quality of [0.7, 0.5, 0.3]) {
      const jpeg = canvas.toDataURL("image/jpeg", quality).split(",", 2)[1];
      if (jpeg && jpeg.length <= 10920) return jpeg;
    }
  } finally {
    bitmap.close();
  }
}

/** Sender-initiated CORS requests. A detached template never loads the document's resources. */
export async function fetchLinkPreview(url: URL, cancellation: AbortSignal): Promise<LinkPreview | undefined> {
  const signal = AbortSignal.any([cancellation, AbortSignal.timeout(7000)]);
  const html = await previewBytes(url, 512 * 1024, /^text\/html$/i, signal);
  if (!html) return;
  const template = document.createElement("template");
  template.innerHTML = await html.text();
  const content = template.content;
  const meta = (key: string) => content.querySelector(`meta[property="${key}" i], meta[name="${key}" i]`)?.getAttribute("content")?.trim();
  const found = meta("og:title") || meta("twitter:title") || content.querySelector("title")?.textContent?.trim();
  const title = found ? [...found.replace(/\s+/gu, " ")].slice(0, 160).join("") : undefined;
  const summary = meta("og:description") || meta("twitter:description") || meta("description");
  const description = summary ? [...summary.replace(/\s+/gu, " ").trim()].slice(0, 240).join("") || undefined : undefined;
  const image = meta("og:image") || meta("twitter:image");
  const imageUrl = image ? URL.parse(image, url) : undefined;
  const picture = imageUrl ? await previewBytes(imageUrl, 1024 * 1024, /^image\/(?:jpeg|png|webp)$/i, signal)
    .then((blob) => blob && thumbnail(blob)).catch(() => undefined) : undefined;
  if (!cancellation.aborted && (title || picture)) return { title, thumbnail: picture, ...(description ? { description } : {}) };
}

/** A shared link's card from the page, when this browser may read it (no error if not). */
export async function shareLinkPreview(link: string): Promise<LinkPreview | undefined> {
  const url = standaloneChatLink(link);
  if (!url || !canFetchLinkPreview(url)) return;
  return fetchLinkPreview(url, AbortSignal.timeout(4000)).catch(() => undefined);
}
