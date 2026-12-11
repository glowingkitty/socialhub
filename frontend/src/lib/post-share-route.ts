export function shortPostId(pathname: string) {
  const match = /^\/p\/([^/]+)\/?$/.exec(pathname);
  if (!match) return null;
  try {
    return decodeURIComponent(match[1]);
  } catch {
    return null;
  }
}

export function shortPostLink(id: string) {
  return new URL("/p/" + encodeURIComponent(id), location.origin).href;
}

/** The final line of a repost or quote is an in-app reference. */
export function postReference(text: string, origin: string) {
  const clean = text.trimEnd();
  const split = clean.lastIndexOf("\n") + 1;
  try {
    const url = new URL(clean.slice(split).trim());
    if (url.origin !== origin || url.username || url.password || url.hash) return null;
    const panel = url.searchParams.get("panel");
    if (!shortPostId(url.pathname) && (url.pathname !== "/" || !/^(event|project|space):.+$/.test(panel ?? ""))) return null;
    return { text: clean.slice(0, split), url: url.href };
  } catch {
    return null;
  }
}
