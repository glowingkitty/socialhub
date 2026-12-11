import { useEffect, useState } from "react";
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
const dateFormat = new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });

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
    <Modal className="report-dialog post-edit-history" aria-label="Edit history" onClose={onClose} data-component="ReportDialog">
      <h2>Edit history</h2>
      {history.status === "loading" && <p role="status">Loading versions…</p>}
      {history.status === "error" && <p className="report-error" role="alert">Couldn’t load edit history.</p>}
      {history.status === "loaded" && (history.versions.length ? (
        <ol>
          {history.versions.map((version) => (
            <li key={version.revision}>
              <time dateTime={version.createdAt}>{dateFormat.format(new Date(version.createdAt))}</time>
              {version.text && <p>{version.text}</p>}
              {version.place && <p className="post-edit-history-place">{version.place}</p>}
            </li>
          ))}
        </ol>
      ) : <p>No previous versions are available.</p>)}
      <div className="report-actions"><button type="button" className="button primary" onClick={onClose}>Done</button></div>
    </Modal>
  );
}
