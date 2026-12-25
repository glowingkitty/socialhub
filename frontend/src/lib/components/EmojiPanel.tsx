import { useEffect, useId, useRef, useState, type KeyboardEvent, type MouseEvent } from "react";
import "./EmojiPanel.css";
import { EMOJI_CATEGORIES, emojiCategoryLabel, recentEmoji, rememberEmoji, searchEmoji, type EmojiItem } from "#lib/emoji";
import { STICKER_PACKS, stickerAltText, stickerPackTitle } from "#lib/stickers";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import Lucide, { type LucideName } from "./Lucide";
import { reducedMotion } from "#lib/motion";
import type { MessageSticker } from "#lib/types";
import { stickerSrc } from "#lib/media";
import StickerView from "./StickerView";
import StickerPacksDialog from "./StickerPacksDialog";
import {
  recentStickers,
  refreshStickerLibrary,
  rememberSticker,
  ownStickerSource,
  stickerAlt,
  useStickerLibrary,
  type OwnPack,
  type PickedSticker,
} from "#lib/sticker-library";

interface Props {
  /** Element id, referenced by the composer's toggle (aria-controls). */
  id: string;
  /** The panel is showing (recently used refreshes on each open, never while picking). */
  open: boolean;
  onEmoji: (char: string) => void;
  onSticker: (sticker: MessageSticker) => void;
  /** A sticker from one of the person's own or imported packs (sent with its artwork). */
  onOwnSticker?: (picked: Extract<PickedSticker, { kind: "own" }>) => void;
  /** Keep the message field focused when picking with a mouse (desktop typing continues). */
  keepFocus?: boolean;
  /** Off where only text can be sent (comments): emoji alone, without the tabs. */
  stickers?: boolean;
}

type Tab = "emoji" | "stickers";

/** Refined: the categories' line icons, as on the board. */
const CATEGORY_ICONS: Record<string, LucideName> = {
  recent: "history", smileys: "smile", hearts: "heart", animals: "leaf", food: "pizza", activities: "bike", travel: "plane", objects: "lightbulb",
};

/**
 * Telegram-style emoji and sticker panel that takes the keyboard's place below the
 * message field: Emoji (search, recently used, categories) and Stickers (local demo packs).
 */
export default function EmojiPanel({ id, open, onEmoji, onSticker, onOwnSticker, keepFocus = false, stickers = true }: Props) {
  const base = useId();
  const [tab, setTab] = useState<Tab>("emoji");
  const [query, setQuery] = useState("");
  // Refined: search is the last button of the row and opens the field in its place.
  const [searching, setSearching] = useState(!REFINED);
  const [recent, setRecent] = useState<EmojiItem[]>(() => recentEmoji());
  const [active, setActive] = useState(recent.length ? "recent" : EMOJI_CATEGORIES[0].id);
  const library = useStickerLibrary();
  const recentPicks = recentStickers(library.packs, library.recent);
  const [packId, setPackId] = useState(() => (library.recent.length ? "recent" : STICKER_PACKS[0].id));
  const [managing, setManaging] = useState(false);
  const scroller = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (open) setRecent(recentEmoji());
  }, [open]);
  // Packs made or imported on another device show up when the sticker tab opens.
  useEffect(() => {
    if (open && tab === "stickers") void refreshStickerLibrary();
  }, [open, tab]);

  const sections = [
    ...(recent.length ? [{ id: "recent", label: t("emoji.recentlyUsed"), icon: "🕘", items: recent }] : []),
    ...EMOJI_CATEGORIES.map((category) => ({ ...category, label: emojiCategoryLabel(category) })),
  ];
  const results = query.trim() ? searchEmoji(query) : null;
  const builtinPack = STICKER_PACKS.find((item) => item.id === packId);
  const ownPack = library.packs.find((item) => item.id === packId);
  const showRecent = packId === "recent" && recentPicks.length > 0;
  const pack = builtinPack ?? (ownPack || showRecent ? undefined : STICKER_PACKS[0]);
  const picks: PickedSticker[] = showRecent
    ? recentPicks
    : ownPack
      ? ownPack.stickers.map((sticker) => ({ kind: "own", sticker, pack: ownPack, alt: stickerAlt(sticker, ownPack) }))
      : pack!.stickers.map((sticker) => ({ kind: "builtin", sticker }));
  const heading = showRecent ? t("emoji.recentlyUsed") : (ownPack?.title ?? stickerPackTitle(pack!));

  function pickSticker(picked: PickedSticker) {
    if (picked.kind === "own" && !onOwnSticker) return;
    rememberSticker(picked);
    if (picked.kind === "builtin") onSticker(picked.sticker);
    else onOwnSticker!(picked);
  }
  const packIcon = (item: OwnPack) =>
    item.stickers[0] ? <StickerView source={ownStickerSource(item.stickers[0])} alt="" size={28} animate={false} /> : <span aria-hidden="true">🗂️</span>;

  function pick(item: EmojiItem) {
    rememberEmoji(item.char);
    onEmoji(item.char);
  }
  // A mouse press must not move focus out of the message field (the caret stays put).
  const holdFocus = (event: MouseEvent) => {
    if (keepFocus) event.preventDefault();
  };

  function jump(sectionId: string) {
    const target = scroller.current?.querySelector<HTMLElement>(`[data-section="${sectionId}"]`);
    if (!target || !scroller.current) return;
    setActive(sectionId);
    // The scroller is the sections' offset parent.
    scroller.current.scrollTo({ top: target.offsetTop, behavior: reducedMotion() ? "auto" : "smooth" });
  }
  function scrolled() {
    const node = scroller.current;
    if (!node || results) return;
    let current = sections[0]?.id;
    for (const section of node.querySelectorAll<HTMLElement>("[data-section]"))
      if (section.offsetTop <= node.scrollTop + 12) current = section.dataset.section!;
    if (current && current !== active) setActive(current);
  }

  // Arrow keys move between emoji (one tab stop per grid area), Home/End jump to the ends.
  function gridKeys(event: KeyboardEvent<HTMLElement>) {
    const buttons = [...event.currentTarget.querySelectorAll<HTMLButtonElement>("button[data-cell]")];
    const index = buttons.indexOf(document.activeElement as HTMLButtonElement);
    if (index < 0) return;
    let next = index;
    if (event.key === "ArrowRight") next = index + 1;
    else if (event.key === "ArrowLeft") next = index - 1;
    else if (event.key === "Home") next = 0;
    else if (event.key === "End") next = buttons.length - 1;
    else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      const from = buttons[index].getBoundingClientRect();
      const down = event.key === "ArrowDown";
      const row = buttons.filter((button) => {
        const box = button.getBoundingClientRect();
        return down ? box.top > from.top + 4 : box.top < from.top - 4;
      });
      const nearestTop = down ? Math.min(...row.map((button) => button.getBoundingClientRect().top)) : Math.max(...row.map((button) => button.getBoundingClientRect().top));
      const line = row.filter((button) => Math.abs(button.getBoundingClientRect().top - nearestTop) < 4);
      const target = line.sort((a, b) => Math.abs(a.getBoundingClientRect().left - from.left) - Math.abs(b.getBoundingClientRect().left - from.left))[0];
      next = target ? buttons.indexOf(target) : index;
    } else return;
    event.preventDefault();
    const target = buttons[Math.max(0, Math.min(buttons.length - 1, next))];
    for (const button of buttons) button.tabIndex = button === target ? 0 : -1;
    target.focus();
    target.scrollIntoView({ block: "nearest" });
  }

  const emojiButton = (item: EmojiItem, first: boolean) => (
    <button
      key={item.char}
      type="button"
      data-cell
      tabIndex={first ? 0 : -1}
      className="emoji-cell"
      aria-label={item.name}
      title={item.name}
      onMouseDown={holdFocus}
      onClick={() => pick(item)}
      data-component="EmojiPanel"
    >
      {item.char}
    </button>
  );

  const tabs = (
      <div role="tablist" aria-label={t("emoji.a11yPanelTabs")} className="panel-tabs" data-component="EmojiPanel">
        {(["emoji", "stickers"] as const).map((name) => (
          <button
            key={name}
            id={`${base}-${name}-tab`}
            type="button"
            role="tab"
            aria-selected={tab === name}
            aria-controls={`${base}-${name}`}
            className="panel-tab"
            onMouseDown={holdFocus}
            onClick={() => setTab(name)}
            data-component="EmojiPanel"
          >
            {REFINED ? <Lucide name={name === "emoji" ? "smile" : "sticker"} size={19} /> : null}
            {name === "emoji" ? t("emoji.tabEmoji") : t("emoji.tabStickers")}
          </button>
        ))}
      </div>
  );

  return (
    <div id={id} role="region" aria-label={t("emoji.a11yPanel")} className="emoji-panel" data-component="EmojiPanel">
      {REFINED && stickers ? tabs : null}
      {tab === "emoji" ? (
        <div role="tabpanel" id={`${base}-emoji`} aria-labelledby={`${base}-emoji-tab`} className="panel-body" data-component="EmojiPanel">
          <div className="panel-top" data-component="EmojiPanel">
            {searching ? <div className="emoji-search-row"><input
              type="search"
              autoFocus={REFINED}
              className="emoji-search"
              aria-label={t("emoji.search")}
              placeholder={t("emoji.search")}
              value={query}
              onChange={(event) => setQuery(event.currentTarget.value)}
              data-component="EmojiPanel"
            />
            {REFINED ? <button type="button" className="category" aria-label={t("common.close")} title={t("common.close")}
              onClick={() => { setQuery(""); setSearching(false); }} data-component="EmojiPanel"><Lucide name="x" size={22} /></button> : null}
            </div> : null}
            {results || (REFINED && searching) ? null : (
              <div role="toolbar" aria-label={t("emoji.a11yCategories")} className="categories" data-component="EmojiPanel">
                {sections.map((section) => (
                  <button
                    key={section.id}
                    type="button"
                    className="category"
                    aria-label={section.label}
                    title={section.label}
                    aria-pressed={active === section.id}
                    onMouseDown={holdFocus}
                    onClick={() => jump(section.id)}
                    data-component="EmojiPanel"
                  >
                    {REFINED ? <Lucide name={CATEGORY_ICONS[section.id] ?? "shapes"} size={22} /> : <span aria-hidden="true">{section.icon}</span>}
                  </button>
                ))}
                {REFINED ? <button type="button" className="category" aria-label={t("emoji.search")} title={t("emoji.search")}
                  onClick={() => setSearching(true)} data-component="EmojiPanel"><Lucide name="search" size={22} /></button> : null}
              </div>
            )}
          </div>
          <div ref={scroller} className="panel-scroll" onScroll={scrolled} onKeyDown={gridKeys} data-component="EmojiPanel">
            {results ? (
              <section aria-label={t("emoji.a11ySearchResults")} data-component="EmojiPanel">
                {results.length ? (
                  <div className="emoji-grid" data-component="EmojiPanel">
                    {results.map((item, index) => emojiButton(item, index === 0))}
                  </div>
                ) : (
                  <p className="panel-empty" role="status" data-component="EmojiPanel">
                    {t("emoji.noResults", { query: query.trim() })}
                  </p>
                )}
              </section>
            ) : (
              sections.map((section, sectionIndex) => (
                <section key={section.id} data-section={section.id} aria-labelledby={`${base}-${section.id}`} data-component="EmojiPanel">
                  <h3 id={`${base}-${section.id}`} className="panel-heading" data-component="EmojiPanel">
                    {section.label}
                  </h3>
                  <div className="emoji-grid" data-component="EmojiPanel">
                    {section.items.map((item, index) => emojiButton(item, sectionIndex === 0 && index === 0))}
                  </div>
                </section>
              ))
            )}
          </div>
        </div>
      ) : (
        <div role="tabpanel" id={`${base}-stickers`} aria-labelledby={`${base}-stickers-tab`} className="panel-body" data-component="EmojiPanel">
          <div role="toolbar" aria-label={t("stickers.packsTitle")} className="categories packs" data-component="EmojiPanel">
            {recentPicks.length ? (
              <button
                type="button"
                className="category pack"
                aria-label={t("emoji.a11yRecentStickers")}
                title={t("emoji.recentlyUsed")}
                aria-pressed={showRecent}
                onMouseDown={holdFocus}
                onClick={() => setPackId("recent")}
                data-component="EmojiPanel"
              >
                {REFINED ? <Lucide name="history" size={22} /> : <span aria-hidden="true">🕘</span>}
              </button>
            ) : null}
            {STICKER_PACKS.map((item) => (
              <button
                key={item.id}
                type="button"
                className="category pack"
                aria-label={stickerPackTitle(item)}
                title={stickerPackTitle(item)}
                aria-pressed={item.id === pack?.id && !showRecent}
                onMouseDown={holdFocus}
                onClick={() => setPackId(item.id)}
                data-component="EmojiPanel"
              >
                <img src={stickerSrc(item.stickers[0])} alt="" width="28" height="28" data-component="EmojiPanel" />
              </button>
            ))}
            {library.packs.map((item) => (
              <button
                key={item.id}
                type="button"
                className="category pack"
                aria-label={item.title}
                title={item.title}
                aria-pressed={item.id === ownPack?.id && !showRecent}
                onMouseDown={holdFocus}
                onClick={() => setPackId(item.id)}
                data-component="EmojiPanel"
              >
                {packIcon(item)}
              </button>
            ))}
            <button
              type="button"
              className="category pack manage"
              aria-label={t("emoji.a11yManagePacks")}
              title={t("emoji.managePacks")}
              onClick={() => setManaging(true)}
              data-component="EmojiPanel"
            >
              {REFINED ? <Lucide name="plus" size={22} /> : <span aria-hidden="true">⚙︎</span>}
            </button>
          </div>
          <div className="panel-scroll" onKeyDown={gridKeys} data-component="EmojiPanel">
            <h3 className="panel-heading" data-component="EmojiPanel">
              {heading}
            </h3>
            {picks.length ? (
              <div className="sticker-grid" data-component="EmojiPanel">
                {picks.map((picked, index) => {
                  const alt = picked.kind === "builtin" ? stickerAltText(picked.sticker) : picked.alt;
                  return (
                    <button
                      key={picked.sticker.id}
                      type="button"
                      data-cell
                      tabIndex={index === 0 ? 0 : -1}
                      className="sticker-cell"
                      aria-label={t("emoji.a11ySendSticker", { alt })}
                      title={alt}
                      onMouseDown={holdFocus}
                      onClick={() => pickSticker(picked)}
                      data-component="EmojiPanel"
                    >
                      {picked.kind === "builtin" ? (
                        <img src={stickerSrc(picked.sticker)} alt="" width="72" height="72" loading="lazy" decoding="async" data-component="EmojiPanel" />
                      ) : (
                        <StickerView source={ownStickerSource(picked.sticker)} alt="" size={72} />
                      )}
                    </button>
                  );
                })}
              </div>
            ) : (
              <p className="panel-empty" role="status" data-component="EmojiPanel">
                {t("emoji.packEmpty")}
              </p>
            )}
          </div>
          {managing ? (
            <StickerPacksDialog
              onClose={() => setManaging(false)}
              onOpenPack={(id) => {
                setPackId(id);
                setManaging(false);
              }}
            />
          ) : null}
        </div>
      )}
      {REFINED || !stickers ? null : tabs}
    </div>
  );
}
