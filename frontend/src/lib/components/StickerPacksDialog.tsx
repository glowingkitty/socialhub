import { useEffect, useRef, useState, type FormEvent } from "react";
import "./StickerPacksDialog.css";
import Modal from "#lib/Modal";
import { STICKER_PACKS, stickerPackTitle } from "#lib/stickers";
import { t, tRich } from "#lib/i18n";
import { stickerSrc } from "#lib/media";
import { useGuestAccount } from "#lib/backend/guest";
import { OWN_STICKER_TYPES } from "#lib/sticker-convert";
import StickerView from "./StickerView";
import {
  addImages,
  createPack,
  deletePack,
  importTelegramPack,
  lookUpTelegramPack,
  ownStickerSource,
  refreshStickerLibrary,
  removeSticker,
  renamePack,
  reorderPacks,
  setPackShare,
  setStickerEmoji,
  stickerErrorText,
  stickerStore,
  useStickerLibrary,
  type OwnPack,
  type Progress,
  type TelegramSet,
} from "#lib/sticker-library";

interface Props {
  onClose: () => void;
  /** Show this pack in the picker. */
  onOpenPack?: (id: string) => void;
  /** Start on the Telegram import with this link (from "Add this pack" on a received sticker). */
  importLink?: string;
}

type View = { kind: "list" } | { kind: "pack"; id: string } | { kind: "create" } | { kind: "import"; link?: string };

/** Manage packs: reorder, rename and delete own packs, create packs from images, import from Telegram. */
export default function StickerPacksDialog({ onClose, onOpenPack, importLink }: Props) {
  const library = useStickerLibrary();
  const [view, setView] = useState<View>(importLink ? { kind: "import", link: importLink } : { kind: "list" });
  const [canEdit, setCanEdit] = useState<boolean | null>(null);
  const openAccount = useGuestAccount();

  useEffect(() => {
    void stickerStore().then((s) => setCanEdit(s.canEdit()));
    void refreshStickerLibrary();
  }, []);

  const pack = view.kind === "pack" ? library.packs.find((p) => p.id === view.id) : undefined;
  const title = view.kind === "pack" ? (pack?.title ?? t("stickers.packFallback")) : view.kind === "create" ? t("stickers.newPackTitle") : view.kind === "import" ? t("stickers.importFromTelegram") : t("stickers.packsTitle");

  return (
    <Modal className="sticker-packs" aria-label={title} onClose={onClose} data-component="StickerPacksDialog">
      <header className="sticker-packs-header" data-component="StickerPacksDialog">
        {view.kind !== "list" ? (
          <button type="button" className="sticker-packs-back" aria-label={t("stickers.a11yBackToPacks")} onClick={() => setView({ kind: "list" })} data-component="StickerPacksDialog">
            ‹
          </button>
        ) : null}
        <h2 data-component="StickerPacksDialog">{title}</h2>
        <button type="button" className="sticker-packs-close" aria-label={t("common.close")} onClick={onClose} data-component="StickerPacksDialog">
          ×
        </button>
      </header>
      {canEdit === false && view.kind !== "list" ? (
        <GuestNotice onAccount={openAccount ? () => openAccount("signup") : undefined} />
      ) : view.kind === "list" ? (
        <PackList packs={library.packs} canEdit={canEdit !== false} error={library.error} onOpen={(id) => setView({ kind: "pack", id })} onCreate={() => setView({ kind: "create" })} onImport={() => setView({ kind: "import" })} onAccount={openAccount ? () => openAccount("signup") : undefined} />
      ) : view.kind === "create" ? (
        <CreatePack onCreated={(id) => setView({ kind: "pack", id })} />
      ) : view.kind === "import" ? (
        <ImportPack initial={view.link ?? ""} onDone={(id) => setView({ kind: "pack", id })} />
      ) : pack ? (
        <PackDetail pack={pack} onDeleted={() => setView({ kind: "list" })} onUse={onOpenPack ? () => onOpenPack(pack.id) : undefined} />
      ) : (
        <p className="sticker-packs-note" data-component="StickerPacksDialog">{t("stickers.packDeleted")}</p>
      )}
    </Modal>
  );
}

function GuestNotice({ onAccount }: { onAccount?: () => void }) {
  return (
    <div className="sticker-packs-guest" role="status" data-component="StickerPacksDialog">
      <p data-component="StickerPacksDialog">{t("stickers.guestNotice")}</p>
      {onAccount ? (
        <button type="button" className="button primary" onClick={onAccount} data-component="StickerPacksDialog">
          {t("stickers.createAccount")}
        </button>
      ) : null}
    </div>
  );
}

function PackList({ packs, canEdit, error, onOpen, onCreate, onImport, onAccount }: { packs: OwnPack[]; canEdit: boolean; error: string | null; onOpen: (id: string) => void; onCreate: () => void; onImport: () => void; onAccount?: () => void }) {
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  async function move(index: number, by: -1 | 1) {
    const ids = packs.map((p) => p.id);
    const [item] = ids.splice(index, 1);
    ids.splice(index + by, 0, item);
    setBusy(true);
    setFailure(null);
    try {
      await reorderPacks(ids);
    } catch (e) {
      setFailure(stickerErrorText(e));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="sticker-packs-body" data-component="StickerPacksDialog">
      {canEdit ? (
        <div className="sticker-packs-actions" data-component="StickerPacksDialog">
          <button type="button" className="button primary" onClick={onCreate} data-component="StickerPacksDialog">
            {t("stickers.newPack")}
          </button>
          <button type="button" className="button outline" onClick={onImport} data-component="StickerPacksDialog">
            {t("stickers.importFromTelegram")}
          </button>
        </div>
      ) : (
        <GuestNotice onAccount={onAccount} />
      )}
      {error || failure ? (
        <p className="sticker-packs-error" role="alert" data-component="StickerPacksDialog">{failure ?? error}</p>
      ) : null}
      {canEdit ? (
        <section aria-label={t("stickers.yourPacks")} data-component="StickerPacksDialog">
          <h3 data-component="StickerPacksDialog">{t("stickers.yourPacks")}</h3>
          {packs.length ? (
            <ol className="sticker-pack-rows" data-component="StickerPacksDialog">
              {packs.map((p, index) => (
                <li key={p.id} className="sticker-pack-row" data-component="StickerPacksDialog">
                  <button type="button" className="sticker-pack-open" onClick={() => onOpen(p.id)} data-component="StickerPacksDialog">
                    <span className="sticker-pack-icon" data-component="StickerPacksDialog">
                      {p.stickers[0] ? <StickerView source={ownStickerSource(p.stickers[0])} alt="" size={40} animate={false} /> : <span aria-hidden="true">🗂️</span>}
                    </span>
                    <span className="sticker-pack-text" data-component="StickerPacksDialog">
                      <strong data-component="StickerPacksDialog">{p.title}</strong>
                      <small data-component="StickerPacksDialog">
                        {p.source.kind === "telegram" ? t("stickers.packCountTelegram", { count: p.stickers.length }) : t("stickers.packCount", { count: p.stickers.length })}
                      </small>
                    </span>
                  </button>
                  <span className="sticker-pack-move" data-component="StickerPacksDialog">
                    <button type="button" aria-label={t("stickers.a11yMoveUp", { pack: p.title })} disabled={busy || index === 0} onClick={() => void move(index, -1)} data-component="StickerPacksDialog">↑</button>
                    <button type="button" aria-label={t("stickers.a11yMoveDown", { pack: p.title })} disabled={busy || index === packs.length - 1} onClick={() => void move(index, 1)} data-component="StickerPacksDialog">↓</button>
                  </span>
                </li>
              ))}
            </ol>
          ) : (
            <p className="sticker-packs-note" data-component="StickerPacksDialog">{t("stickers.noPacks")}</p>
          )}
        </section>
      ) : null}
      <section aria-label={t("stickers.a11yBuiltinPacks")} data-component="StickerPacksDialog">
        <h3 data-component="StickerPacksDialog">{t("stickers.builtin")}</h3>
        <ul className="sticker-pack-rows" data-component="StickerPacksDialog">
          {STICKER_PACKS.map((p) => (
            <li key={p.id} className="sticker-pack-row builtin" data-component="StickerPacksDialog">
              <span className="sticker-pack-icon" data-component="StickerPacksDialog">
                <img src={stickerSrc(p.stickers[0])} alt="" width="40" height="40" data-component="StickerPacksDialog" />
              </span>
              <span className="sticker-pack-text" data-component="StickerPacksDialog">
                <strong data-component="StickerPacksDialog">{stickerPackTitle(p)}</strong>
                <small data-component="StickerPacksDialog">{t("stickers.builtinCount", { count: p.stickers.length })}</small>
              </span>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}

function CreatePack({ onCreated }: { onCreated: (id: string) => void }) {
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      onCreated((await createPack(name)).id);
    } catch (e) {
      setError(stickerErrorText(e));
    } finally {
      setBusy(false);
    }
  }
  return (
    <form className="sticker-packs-body" onSubmit={submit} data-component="StickerPacksDialog">
      <label data-component="StickerPacksDialog">
        {t("stickers.packName")}
        <input value={name} maxLength={64} required autoFocus onChange={(e) => setName(e.currentTarget.value)} data-component="StickerPacksDialog" />
      </label>
      <p className="sticker-packs-note" data-component="StickerPacksDialog">{t("stickers.rights")}</p>
      {error ? <p className="sticker-packs-error" role="alert" data-component="StickerPacksDialog">{error}</p> : null}
      <button type="submit" className="button primary" disabled={busy || !name.trim()} data-component="StickerPacksDialog">
        {t("stickers.createPack")}
      </button>
    </form>
  );
}

function ProgressView({ progress, kind }: { progress: Progress; kind: "imported" | "added" }) {
  const finished = progress.done >= progress.total;
  const counts = { done: progress.total - progress.failed.length, total: progress.total, failed: progress.failed.length, current: progress.done + 1 };
  const imported = kind === "imported";
  return (
    <div className="sticker-progress" data-component="StickerPacksDialog">
      <p role="status" data-component="StickerPacksDialog">
        {finished
          ? progress.failed.length
            ? imported ? t("stickers.progressImportedFailed", counts) : t("stickers.progressAddedFailed", counts)
            : imported ? t("stickers.progressImported", counts) : t("stickers.progressAdded", counts)
          : imported ? t("stickers.progressImporting", counts) : t("stickers.progressAdding", counts)}
      </p>
      <progress max={progress.total || 1} value={progress.done} aria-label={imported ? t("stickers.a11yProgressImported") : t("stickers.a11yProgressAdded")} data-component="StickerPacksDialog" />
      {progress.failed.length ? (
        <details open={finished} data-component="StickerPacksDialog">
          <summary data-component="StickerPacksDialog">{t("stickers.failedCount", { count: progress.failed.length })}</summary>
          <ul data-component="StickerPacksDialog">
            {progress.failed.map((f, i) => (
              <li key={i} data-component="StickerPacksDialog">
                {t("stickers.failedLine", { label: f.label, reason: f.reason })}
              </li>
            ))}
          </ul>
        </details>
      ) : null}
    </div>
  );
}

function ImportPack({ initial, onDone }: { initial: string; onDone: (id: string) => void }) {
  const [link, setLink] = useState(initial);
  const [found, setFound] = useState<TelegramSet | null>(null);
  const [progress, setProgress] = useState<Progress | null>(null);
  const [pack, setPack] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const abort = useRef<AbortController | null>(null);
  useEffect(() => () => abort.current?.abort(), []);

  async function look(event?: FormEvent) {
    event?.preventDefault();
    setBusy(true);
    setError(null);
    setFound(null);
    try {
      setFound(await lookUpTelegramPack(link));
    } catch (e) {
      setError(stickerErrorText(e));
    } finally {
      setBusy(false);
    }
  }
  async function start() {
    if (!found) return;
    setBusy(true);
    setError(null);
    abort.current = new AbortController();
    try {
      const result = await importTelegramPack(found, setProgress, abort.current.signal);
      setPack(result.pack.id);
    } catch (e) {
      setError(stickerErrorText(e));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="sticker-packs-body" data-component="StickerPacksDialog">
      {!progress ? (
        <form onSubmit={look} className="sticker-import-form" data-component="StickerPacksDialog">
          <label data-component="StickerPacksDialog">
            {t("stickers.telegramLink")}
            <input value={link} inputMode="url" autoComplete="off" spellCheck={false} placeholder="t.me/addstickers/name" /* i18n-ignore */ required onChange={(e) => setLink(e.currentTarget.value)} data-component="StickerPacksDialog" />
          </label>
          <button type="submit" className="button outline" disabled={busy || !link.trim()} data-component="StickerPacksDialog">
            {t("stickers.findPack")}
          </button>
        </form>
      ) : null}
      <p className="sticker-packs-note" data-component="StickerPacksDialog">
        {t("stickers.importNote")} {t("stickers.rights")}
      </p>
      {error ? <p className="sticker-packs-error" role="alert" data-component="StickerPacksDialog">{error}</p> : null}
      {found && !progress ? (
        <div className="sticker-import-found" data-component="StickerPacksDialog">
          <p data-component="StickerPacksDialog">
            <strong data-component="StickerPacksDialog">{found.title}</strong> · {found.truncated
              ? t("stickers.foundCountTruncated", { count: found.stickers.length, total: found.total })
              : t("stickers.foundCount", { count: found.stickers.length })}
          </p>
          <button type="button" className="button primary" disabled={busy} onClick={() => void start()} data-component="StickerPacksDialog">
            {t("stickers.addToMyStickers")}
          </button>
        </div>
      ) : null}
      {progress ? <ProgressView progress={progress} kind="imported" /> : null}
      {pack && !busy ? (
        <button type="button" className="button primary" onClick={() => onDone(pack)} data-component="StickerPacksDialog">
          {t("stickers.openPack")}
        </button>
      ) : null}
    </div>
  );
}

function PackDetail({ pack, onDeleted, onUse }: { pack: OwnPack; onDeleted: () => void; onUse?: () => void }) {
  const [name, setName] = useState(pack.title);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [progress, setProgress] = useState<Progress | null>(null);
  const files = useRef<HTMLInputElement>(null);
  const [share, setShare] = useState(pack.share);
  useEffect(() => setName(pack.title), [pack.title]);
  useEffect(() => setShare(pack.share), [pack.share]);

  async function run(f: () => Promise<unknown>) {
    setBusy(true);
    setError(null);
    try {
      await f();
    } catch (e) {
      setError(stickerErrorText(e));
    } finally {
      setBusy(false);
    }
  }
  const source = pack.source.kind === "telegram" ? pack.source : null;
  return (
    <div className="sticker-packs-body" data-component="StickerPacksDialog">
      <form
        className="sticker-rename"
        onSubmit={(e) => {
          e.preventDefault();
          void run(() => renamePack(pack.id, name));
        }}
        data-component="StickerPacksDialog"
      >
        <label data-component="StickerPacksDialog">
          {t("stickers.name")}
          <input value={name} maxLength={64} required onChange={(e) => setName(e.currentTarget.value)} data-component="StickerPacksDialog" />
        </label>
        <button type="submit" className="button outline" disabled={busy || !name.trim() || name.trim() === pack.title} data-component="StickerPacksDialog">
          {t("stickers.rename")}
        </button>
      </form>
      {source ? (
        <div className="sticker-attribution" data-component="StickerPacksDialog">
          <p data-component="StickerPacksDialog">
            {tRich("stickers.importedFrom", { title: source.title, b: (chunks) => <strong data-component="StickerPacksDialog">{chunks}</strong> })}
          </p>
          <a href={source.link} target="_blank" rel="noopener noreferrer" data-component="StickerPacksDialog">{source.link.replace(/^https:\/\//, "")}</a>
          <label className="sticker-share" data-component="StickerPacksDialog">
            <input
              type="checkbox"
              checked={share}
              onChange={(e) => {
                const next = e.currentTarget.checked;
                setShare(next);
                void setPackShare(pack.id, next).catch((err) => {
                  setShare(!next);
                  setError(stickerErrorText(err));
                });
              }}
              data-component="StickerPacksDialog"
            />
            {t("stickers.shareLink")}
          </label>
        </div>
      ) : null}
      {error ? <p className="sticker-packs-error" role="alert" data-component="StickerPacksDialog">{error}</p> : null}
      <div className="sticker-packs-actions" data-component="StickerPacksDialog">
        <button type="button" className="button primary" disabled={busy} onClick={() => files.current?.click()} data-component="StickerPacksDialog">
          {t("stickers.addStickers")}
        </button>
        {onUse ? (
          <button type="button" className="button outline" onClick={onUse} data-component="StickerPacksDialog">
            {t("stickers.showInPicker")}
          </button>
        ) : null}
        <input
          ref={files}
          type="file"
          accept={OWN_STICKER_TYPES}
          multiple
          hidden
          aria-label={t("stickers.a11yChooseImages")}
          onChange={(e) => {
            const list = [...(e.currentTarget.files ?? [])];
            e.currentTarget.value = "";
            if (list.length) void run(() => addImages(pack.id, list, setProgress));
          }}
          data-component="StickerPacksDialog"
        />
      </div>
      <p className="sticker-packs-note" data-component="StickerPacksDialog">{t("stickers.imageNote")}</p>
      {progress ? <ProgressView progress={progress} kind="added" /> : null}
      {pack.stickers.length ? (
        <ul className="sticker-edit-grid" aria-label={t("stickers.a11yStickersInPack")} data-component="StickerPacksDialog">
          {pack.stickers.map((sticker, index) => (
            <li key={sticker.id} className="sticker-edit-cell" data-component="StickerPacksDialog">
              <StickerView source={ownStickerSource(sticker)} alt={sticker.emoji ? t("stickers.a11yStickerNumberEmoji", { number: index + 1, emoji: sticker.emoji }) : t("stickers.a11yStickerNumber", { number: index + 1 })} size={72} />
              <input
                className="sticker-emoji"
                aria-label={t("stickers.a11yEmojiFor", { number: index + 1 })}
                placeholder="🙂"
                defaultValue={sticker.emoji}
                maxLength={8}
                onBlur={(e) => {
                  const value = e.currentTarget.value.trim();
                  if (value !== sticker.emoji) void run(() => setStickerEmoji(sticker.id, value));
                }}
                data-component="StickerPacksDialog"
              />
              <button type="button" className="sticker-remove" aria-label={t("stickers.a11yRemove", { number: index + 1 })} disabled={busy} onClick={() => void run(() => removeSticker(sticker.id))} data-component="StickerPacksDialog">
                ×
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      <div className="sticker-danger" data-component="StickerPacksDialog">
        {confirm ? (
          <>
            <p data-component="StickerPacksDialog">{t("stickers.deleteConfirm", { pack: pack.title, count: pack.stickers.length })}</p>
            <button type="button" className="button outline sticker-packs-danger" disabled={busy} onClick={() => void run(async () => { await deletePack(pack.id); onDeleted(); })} data-component="StickerPacksDialog">
              {t("stickers.deletePack")}
            </button>
            <button type="button" className="button outline" onClick={() => setConfirm(false)} data-component="StickerPacksDialog">
              {t("stickers.keepIt")}
            </button>
          </>
        ) : (
          <button type="button" className="button outline sticker-packs-danger" onClick={() => setConfirm(true)} data-component="StickerPacksDialog">
            {t("stickers.deletePackEllipsis")}
          </button>
        )}
      </div>
    </div>
  );
}
