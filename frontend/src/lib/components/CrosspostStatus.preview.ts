import { previewApi, previewConnected, previewResults } from "./crosspost-preview";

// One sent, one queued, one failed with Buffer's reason (synthetic channels on example.org).
export default { postId: "preview-post", rows: previewResults, api: previewApi(previewConnected) };
export const variants = {
  waiting: { postId: "preview-waiting", rows: [{ ...previewResults[0], status: "pending" }], api: previewApi(previewConnected) },
  allSent: { postId: "preview-sent", rows: previewResults.slice(0, 2), api: previewApi(previewConnected) },
};
