import type { FileLimitQuestion } from "#lib/file-limit";

const answer = (smaller: boolean) => document.dispatchEvent(new CustomEvent("preview-action", { detail: smaller ? "smaller" : "no" }));
const video: FileLimitQuestion = { video: true, size: 48 * 1024 ** 2, smaller: 9 * 1024 ** 2, answer };
export default { question: video };
export const variants = {
  long: { question: { ...video, size: 96 * 1024 ** 2, smaller: undefined } },
  file: { question: { video: false, size: 14 * 1024 ** 2, answer } },
};
