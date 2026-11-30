import { useLayoutEffect, useRef, useState } from "react";
import { cropStyle, type CropPoint } from "#lib/profile-backgrounds";
import "./BackgroundImage.css";

/**
 * A profile background filling its (already sized) box: "cover" with the chosen visible area.
 * The box keeps its size and shows the surface colour until the picture has loaded, then it
 * fades in, so nothing shifts. Decorative (`alt=""`); the AI label is added by the caller.
 */
export default function BackgroundImage({ src, crop, className = "" }: { src: string; crop: CropPoint; className?: string }) {
  const [loaded, setLoaded] = useState(false);
  const img = useRef<HTMLImageElement>(null);
  // decode() settles for a new picture and for one that finished before React listened.
  useLayoutEffect(() => {
    const el = img.current;
    setLoaded(false);
    if (!el) return;
    let live = true;
    el.decode().then(
      () => live && setLoaded(true),
      () => live && el.complete && el.naturalWidth > 0 && setLoaded(true),
    );
    return () => {
      live = false;
    };
  }, [src]);
  return (
    <span className={["background-image", className].filter(Boolean).join(" ")} data-loaded={loaded} data-component="BackgroundImage">
      <img
        ref={img}
        src={src}
        alt=""
        decoding="async"
        draggable={false}
        onLoad={() => setLoaded(true)}
        style={cropStyle(crop)}
        data-component="BackgroundImage"
      />
    </span>
  );
}
