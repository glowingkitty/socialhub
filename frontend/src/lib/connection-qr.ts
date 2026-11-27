/**
 * Text of the rotating connection QR. The server-signed token comes first. The shower's
 * local username follows after `#u=`, so the scanner's confirmation screen can name them.
 * The name is only part of the printed code and never goes through the server. The server
 * only ever sees the token. After the request, the username is confirmed end-to-end with
 * the peer card exchange.
 */
const TOKEN = /^v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}$/;

export function connectionQrText(token: string, username: string) {
  return username ? `${token}#u=${username}` : token;
}

export function parseConnectionQr(text: string): { token: string; username: string } | null {
  const [token, suffix = ""] = text.trim().split("#", 2);
  if (!TOKEN.test(token)) return null;
  const username = suffix.match(/^u=([a-z][a-z0-9_]{2,39})$/)?.[1] ?? "";
  return { token, username };
}
