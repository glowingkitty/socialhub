import type { Message } from "#lib/types";

const item = (model: "apple" | "offline") => ({
  message: {
    id: `summary-${model}`, authorId: "preview-lena", time: "14:31", text: "Call summary",
    callSummary: {
      call: "c1", model,
      bullets: [
        "Saturday market at nine; Lena brings the bikes, you bring coffee.", // i18n-ignore: sample generated summary
        "Sam may join: Lena messages him tonight.", // i18n-ignore: sample generated summary
        "Rain plan: the café on the corner instead.", // i18n-ignore: sample generated summary
      ],
    },
  } satisfies Message,
});
export default item("apple");
export const variants = { apple: item("apple"), offline: item("offline") };
