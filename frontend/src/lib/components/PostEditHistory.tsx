import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import { formatDateTime } from "#lib/i18n/format";
import Modal from "#lib/Modal";
import type { Post, PostEditVersion } from "#lib/types";
import "./ReportDialog.css";
import "./PostEditDialog.css";

interface Props {
  post: Post;
  getHistory: (post: Post) => Promise<PostEditVersion[]>;
  onClose: () => void;
}

type History = { status: "loading" | "error" } | { status: "loaded"; versions: PostEditVersion[] };


export default function PostEditHistory({ post, getHistory, onClose }: Props) {
  const [history, setHistory] = useState<History>({ status: "loading" });

  useEffect(() => {
    let closed = false;
    void getHistory(post).then(
      (versions) => { if (!closed) setHistory({ status: "loaded", versions }); },
      () => { if (!closed) setHistory({ status: "error" }); },
    );
    return () => { closed = true; };
  }, [getHistory, post]);

  return (
    <Modal className="report-dialog post-edit-history" aria-label={t("posts.editHistory")} onClose={onClose} data-component="ReportDialog">
      <h2>{t("posts.editHistory")}</h2>
      {history.status === "loading" && <p role="status">{t("posts.editHistoryLoading")}</p>}
      {history.status === "error" && <p className="report-error" role="alert">{t("posts.editHistoryFailed")}</p>}
      {history.status === "loaded" && (history.versions.length ? (
        <ol>
          {history.versions.map((version) => (
            <li key={version.revision}>
              <time dateTime={version.createdAt}>{formatDateTime(version.createdAt)}</time>
              {version.text && <p>{version.text}</p>}
              {version.place && <p className="post-edit-history-place">{version.place}</p>}
            </li>
          ))}
        </ol>
      ) : <p>{t("posts.editHistoryEmpty")}</p>)}
      <div className="report-actions"><button type="button" className="button primary" onClick={onClose}>{t("common.done")}</button></div>
    </Modal>
  );
}
