import { useCallback, useRef } from "react";
import { backend } from "#lib/backend";
import { blockPerson } from "#lib/blocks";
import { demo, notify, saveDemo } from "#lib/demo";
import type { Post } from "#lib/types";
import ReportDialog from "./ReportDialog";
import ReportSheet from "./ReportSheet";

export default function PostReport({ post, authorName, onClose }:
  { post: Post; authorName: string; onClose: (gone?: boolean) => void }) {
  const blockOnClose = useRef(false);
  const posts = backend().posts;
  const lookup = useCallback(() => posts.postReportReceipt!({ id: post.id, revision: post.revision }),
    [posts, post.id, post.revision]);
  if (posts.reportPost) return (
    <ReportSheet key={post.revision ?? 0} noun="post" encrypted={post.audience !== "public"} authorName={authorName}
      lookup={posts.postReportReceipt ? lookup : undefined}
      report={(category) => posts.reportPost!({ id: post.id, text: post.text, revision: post.revision }, category, false)}
      humanReview={(id) => posts.requestHumanReview!(id)}
      hide={() => posts.hide!({ id: post.id })}
      block={() => { blockOnClose.current = true; }}
      onClose={(gone) => {
        if (blockOnClose.current) blockPerson(post.authorId);
        if (gone) {
          demo.posts = demo.posts.filter((entry) => entry.id !== post.id);
          saveDemo();
        }
        onClose(gone || blockOnClose.current);
      }} />
  );
  return <ReportDialog kind="post" encrypted={post.audience !== "public"} onClose={onClose}
    onSend={async (reason, note) => {
      const result = await posts.report!({ kind: "post", id: post.id, reason, note });
      notify(result.restricted ? "Thanks. The post is hidden while a person reviews it." : "Thanks for reporting. The post is hidden for you.");
    }} />;
}
