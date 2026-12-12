import { previewApi, previewConnected, previewResults } from "./crosspost-preview";

// Published, queued and failed destinations with Buffer's reason (synthetic channels on example.org).
export default { postId: "preview-post", rows: previewResults, api: previewApi(previewConnected) };
export const variants = {
  waiting: { postId: "preview-waiting", rows: [{ ...previewResults[0], status: "pending", url: null }], api: previewApi(previewConnected) },
  allSent: { postId: "preview-sent", rows: previewResults.filter(({ status }) => status === "sent"), api: previewApi(previewConnected) },
};
