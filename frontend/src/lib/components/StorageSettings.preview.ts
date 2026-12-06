import type { StorageView } from "./StorageSettings";

function thumb(a: string, b: string) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="88" height="88"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs><rect width="88" height="88" fill="url(#g)"/><circle cx="60" cy="28" r="11" fill="#fff8"/></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}
const now = Date.parse("2026-12-06T12:00:00Z");
const usage: StorageView = {
  total: 5_412_000,
  chats: [
    { id: "christopher", title: "Christopher", bytes: 3_120_000, files: 3 },
    { id: "makers", title: "Friday Makers", bytes: 1_840_000, files: 2 },
    { id: "lena", title: "Lena", bytes: 452_000, files: 1 },
  ],
  largest: [
    { id: "a", chat: "christopher", chatTitle: "Christopher", bytes: 1_240_000, at: now - 9 * 86_400_000, thumb: thumb("#ae5136", "#f2dfd2"), label: "photo" },
    { id: "b", chat: "makers", chatTitle: "Friday Makers", bytes: 960_000, at: now - 12 * 86_400_000, thumb: thumb("#167b80", "#d0ece8"), label: "photo" },
    { id: "c", chat: "christopher", chatTitle: "Christopher", bytes: 940_000, at: now - 9 * 86_400_000, thumb: thumb("#3f7d4e", "#d8ecd9"), label: "photo" },
    { id: "d", chat: "lena", chatTitle: "Lena", bytes: 452_000, at: now - 3 * 86_400_000, label: "photo" },
  ],
};
const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onDeleteFile: (file: { id: string }) => action(`file ${file.id}`),
  onDeleteChat: (chat: { id: string }) => action(`chat ${chat.id}`),
};
export default { usage, ...callbacks };
export const variants = {
  empty: { usage: { total: 0, chats: [], largest: [] }, ...callbacks },
  counting: { usage: null, ...callbacks },
  unavailable: { usage: null, unavailable: true, ...callbacks },
};
