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
