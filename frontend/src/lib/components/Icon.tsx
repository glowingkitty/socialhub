import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import { SECTION_GLYPHS } from "./section-glyphs";
import "./Icon.css";
interface Props {
  name: string;
  width?: number;
  height?: number;
}
export default function Icon(props: Props) {
  useStore();
  const { name, width, height } = props;
  const glyph = SECTION_GLYPHS[name];
  if (glyph) return (
    <span aria-hidden="true" className="icon" data-component="Icon">
      <svg width={width ?? glyph.size} height={height ?? glyph.size} viewBox={`0 0 ${glyph.size} ${glyph.size}`}
        fill={glyph.stroke ? "none" : "currentColor"} stroke={glyph.stroke ? "currentColor" : undefined} strokeWidth={glyph.stroke}
        focusable="false" data-component="Icon">
        {/* Round ends only where the artwork has them: the globe's two parallels. */}
        {glyph.paths.map((d, index) => <path key={index} d={d} strokeLinecap={glyph.stroke && index === 2 ? "round" : undefined} strokeLinejoin={glyph.stroke && index === 2 ? "round" : undefined} />)}
      </svg>
    </span>
  );
  // Keep the original Figma artwork and intrinsic dimensions; only its paint follows currentColor.
  const icons: Record<
    string,
    {
      src: string;
      width: number;
      height: number;
    }
  > = {
    settings: {
      src: "/figma/desktop-imgMaskGroup.svg",
      width: 26.4,
      height: 26.4,
    },
    search: {
      src: "/figma/desktop-imgFaSearch.svg",
      width: 25.2,
      height: 25.2,
    },
    filter: {
      src: "/figma/people-imgAtIconsFilter.svg",
      width: 32,
      height: 32,
    },
    more: { src: "/figma/people-imgGroup.svg", width: 30, height: 6 },
    share: {
      src: "/figma/people-imgClarityShareSolid.svg",
      width: 18,
      height: 18,
    },
    heart: {
      src: "/figma/posts-imgAntDesignHeartFilled.svg",
      width: 27,
      height: 27,
    },
    comment: { src: "/figma/posts-imgBxsComment.svg", width: 24, height: 24 },
    miniComment: {
      src: "/figma/posts-imgBxsComment1.svg",
      width: 12,
      height: 12,
    },
    ai: { src: "/figma/posts-imgNrkAiSolid.svg", width: 19, height: 19 },
    back: {
      src: "/figma/chats-detail-weui-back-filled.svg",
      width: 13.5,
      height: 24,
    },
    memberBack: {
      src: "/figma/profile-member-weui-back-filled.svg",
      width: 13.5,
      height: 24,
    },
    profileBack: {
      src: "/figma/profile-share-weui-back-filled.svg",
      width: 13.5,
      height: 24,
    },
    chatFilter: {
      src: "/figma/chats-list-at-icons-filter.svg",
      width: 32,
      height: 32,
    },
    camera: { src: "/figma/contact-form-group.svg", width: 49, height: 36.75 },
    attachment: {
      src: "/figma/chats-detail-gridicons-attachment.svg",
      width: 24,
      height: 24,
    },
    emoji: {
      src: "/figma/chats-detail-group1.svg",
      width: 22.6667,
      height: 22.6672,
    },
    microphone: {
      src: "/figma/chats-detail-fa-solid-microphone.svg",
      width: 15.2008,
      height: 21.6004,
    },
  };
  let artwork = icons[name];
  return (
    <>
      <span
        aria-hidden={"true"}
        className={["icon", !!artwork ? "artwork" : ""]
          .filter(Boolean)
          .join(" ")}
        style={
          {
            "--icon-source": artwork ? `url("${artwork.src}")` : undefined,
          } as CSSProperties
        }
        data-component="Icon"
      >
        {artwork ? (
          <>
            <img
              src={artwork.src}
              width={width ?? artwork.width}
              height={height ?? artwork.height}
              alt={""}
              data-component="Icon"
            />
          </>
        ) : (
          <>
            {" "}
            <span data-component="Icon">
              {name === "close"
                ? "×"
                : name === "add"
                  ? "+"
                  : name === "send"
                    ? "↑"
                    : name === "check"
                      ? "✓"
                      : name === "search"
                        ? "⌕"
                        : "↗"}
            </span>
          </>
        )}
      </span>
    </>
  );
}
