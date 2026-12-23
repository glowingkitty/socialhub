// AGPL-3.0 section 13: people who use the hosted app must be able to get the source of the
// running version. Settings → About links here. A build that knows its commit sets
// VITE_SOURCE_REVISION (a 7-40 character hex SHA) and the link opens that exact tree.
export const SOURCE_REPOSITORY_URL = "https://github.com/glowingkitty/socialhub";

export function sourceCodeUrl(revision: string | undefined = (import.meta as { env?: Record<string, string | undefined> }).env?.VITE_SOURCE_REVISION): string {
  return revision && /^[0-9a-f]{7,40}$/i.test(revision) ? `${SOURCE_REPOSITORY_URL}/tree/${revision}` : SOURCE_REPOSITORY_URL;
}
