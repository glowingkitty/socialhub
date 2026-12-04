import { useViewerGestures } from "./viewer-gestures";

export default function ProfileZoomImage({ src, alt }: { src: string; alt: string }) {
  const gestures = useViewerGestures({ tap() {}, close() {}, navigationAllowed: false,
    scroll: { time: 0, delta: 0, used: false } });
  return <div ref={gestures.stage} className="profile-zoom-stage" {...gestures.stageHandlers}>
    <img src={src} alt={alt} draggable={false} data-avatar-image
      onLoad={({ currentTarget }) => gestures.setMediaSize(currentTarget.naturalWidth, currentTarget.naturalHeight)} />
  </div>;
}
