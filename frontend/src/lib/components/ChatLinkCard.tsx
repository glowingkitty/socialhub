import { standaloneChatLink } from "#lib/link-preview";
import type { LinkPreview } from "#lib/types";
import "./ChatLinkCard.css";

interface Props {
  text: string;
  preview?: LinkPreview;
  draft?: boolean;
}

export default function ChatLinkCard({ text, preview, draft = false }: Props) {
  const url = standaloneChatLink(text);
  if (!url) return null;
  const image = preview?.thumbnail && /^[A-Za-z0-9+/]+={0,2}$/.test(preview.thumbnail) && preview.thumbnail.length <= 10924
    ? `data:image/jpeg;base64,${preview.thumbnail}` : undefined;
  const contents = <>
    {image && <img className="chat-link-thumbnail" loading="lazy" decoding="async" src={image} alt="" draggable={false} />}
    <span className="chat-link-text">
      {preview?.title && <span className="chat-link-title" dir="auto">{preview.title}</span>}
      {preview?.description && <span className="chat-link-description" dir="auto">{preview.description}</span>}
      <span className="chat-link-domain" dir="ltr">{url.hostname}</span>
    </span>
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M13 5h6v6m0-6-8 8m5 0v5H6V8h5" />
    </svg>
  </>;
  if (draft) return <div className="chat-link-card" data-component="ChatLinkCard">{contents}</div>;
  const external = url.origin !== location.origin;
  return <a className="chat-link-card" data-component="ChatLinkCard" href={url.href}
    target={external ? "_blank" : undefined} rel={external ? "noopener noreferrer" : undefined}>{contents}</a>;
}
