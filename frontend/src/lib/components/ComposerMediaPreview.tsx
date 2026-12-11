import { useEffect, useState } from "react";
import type { PreparedPostMedia } from "#lib/demo-post-media";
import type { PostMediaView } from "#lib/demo-post-store";
import type { PhotoEdit } from "#lib/photo-edit";
import type { Post } from "#lib/types";
import { demo } from "#lib/demo";
import PostMediaViewer from "./PostMediaViewer";
import PhotoEditor from "./PhotoEditor";

export interface ComposerMediaPreviewProps {
  media: readonly PreparedPostMedia[];
  /** The attachment opened first. */
  index: number;
  /** Ids whose edits are still being applied. */
  applying?: readonly string[];
  /** The original photo and saved edit of an attachment; editing is off without it. */
  original?: (mediaId: string) => { source: Blob; edit: PhotoEdit | null } | undefined;
  /** Omit to show the attachments without editing (while posting). */
  onEdit?: (mediaId: string, edit: PhotoEdit | null) => void;
  onClose: () => void;
}

/** The post viewer for attachments that are not posted yet; photos open the editor. */
export default function ComposerMediaPreview({ media, index, applying = [], original, onEdit, onClose }: ComposerMediaPreviewProps) {
  const [items, setItems] = useState<PostMediaView[] | null>(null);
  const [editing, setEditing] = useState<string | null>(null);

  useEffect(() => {
    const urls: string[] = [];
    const url = (blob: Blob | undefined) => {
      if (!blob) return "";
      const value = URL.createObjectURL(blob);
      urls.push(value);
      return value;
    };
    setItems(media.map((item) => {
      const thumbnail = url(item.thumbnail);
      return {
        kind: item.kind,
        source: url(item.file),
        feed: item.feed ? url(item.feed) : thumbnail,
        thumbnail,
        poster: item.poster ? url(item.poster) : undefined,
        width: item.width,
        height: item.height,
        duration: item.duration,
      };
    }));
    return () => urls.forEach((value) => URL.revokeObjectURL(value));
  }, [media]);

  const draftPost: Post = {
    id: "composer-draft", authorId: demo.me.id, text: "", time: "", audience: "met",
    liked: false, likes: 0, comments: [], mediaLayout: (media[index]?.height ?? 0) > (media[index]?.width ?? 0) ? "portrait" : "landscape",
  };
  const editingMedia = editing ? media.find(({ id }) => id === editing) : undefined;
  const editingOriginal = editingMedia ? original?.(editingMedia.id) : undefined;
  if (!items?.length) return null;
  return <>
    <PostMediaViewer
      post={draftPost}
      draft={{
        items,
        index: Math.min(index, items.length - 1),
        busy: applying.map((id) => media.findIndex((item) => item.id === id)).filter((position) => position >= 0),
        onEdit: onEdit && original ? (position) => {
          const item = media[position];
          if (item?.kind === "image" && !item.document && original(item.id)) setEditing(item.id);
        } : undefined,
      }}
      onAuthor={() => {}}
      onClose={onClose}
    />
    {editingMedia && editingOriginal && <PhotoEditor
      source={editingOriginal.source}
      initial={editingOriginal.edit}
      fallbackSize={{ width: editingMedia.width, height: editingMedia.height }}
      onCancel={() => setEditing(null)}
      onDone={(edit) => {
        setEditing(null);
        onEdit?.(editingMedia.id, edit);
      }}
    />}
  </>;
}
