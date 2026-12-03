import { appendFixtureMessage } from "#lib/fixture-messages";
import { matchesSearch } from "#lib/search-text";
import { chatMetAt } from "#lib/chat-met";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import FilterPanel from "#lib/components/FilterPanel";
import { CHAT_WHO, activeChatFilters, chatFilter, chatFilterLabel, chatMatches } from "#lib/chat-filter";
import {
  Fragment,
  useEffect,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "./page-state";
import "./ChatsPage.css";
import Icon from "#lib/components/Icon";
import CallIcon from "#lib/components/CallIcons";
import CallLine from "#lib/components/CallLine";
import { callInChat, calls, startCall } from "#lib/calls/state";
import { CallHeaderControl } from "#lib/components/CallPill";
import { scrollEdges } from "#lib/scrollEdges";
import { sectionHref } from "#lib/navigation";
import { goto, usePage } from "#lib/router";
import { panels, openPanel, closePanel, historyBackLabel } from "#lib/panels";
import { demo, ui, notify, personById, saveDemo, startChat } from "#lib/demo";
import type { Person } from "#lib/types";
import ChatListItem from "#lib/components/ChatListItem";
import ChatSwipeRow, { swipeRows } from "#lib/components/ChatSwipeRow";
import ChatActionsMenu from "#lib/components/ChatActionsMenu";
import {
  MUTE_CHOICES,
  REMIND_CHOICES,
  chatListOrder,
  isMuted,
  muteUntil,
  remindAt,
  reminderLabel,
  toggleUnread,
  type ChatAction,
} from "#lib/chat-actions";
import { askNotificationPermission, setChatReminder } from "#lib/chat-reminders";
import { isUnanswered } from "#lib/reply-reminders";
import type { Conversation } from "#lib/types";
import MessageBubble from "#lib/components/MessageBubble";
import MessageComposer from "#lib/components/MessageComposer";
import { avatarSrc } from "#lib/media";
import NewGroupDialog from "#lib/components/NewGroupDialog";
import GroupInfo from "#lib/components/GroupInfo";
import { canCreateGroups, chatAvatar, groupCandidates, groups, isGroup, systemText } from "#lib/group-chats";
import ChatMediaGrid from "#lib/components/ChatMediaGrid";
import ChatMediaViewer from "#lib/components/ChatMediaViewer";
import { adoptLocalChatMedia, isChatMediaFile, localChatMedia, prepareChatMedia, storeDemoChatMedia, type ChatItem, type PreparedChatMedia } from "#lib/chat-media";
import { prepareChatFile, type PreparedChatFile } from "#lib/chat-files";
import ChatFiles from "#lib/components/ChatFiles";
import type { Message } from "#lib/types";

/** Prepared items of the sender's own messages still sending (for Retry), by message id. */
const sendingMedia = new Map<string, { chatId: string; text: string; items: ChatItem[] }>();
interface Props {
  initialSelectedId?: string;
  inShell?: boolean;
  panel?: boolean;
  onClose?: () => void;
}

/** A Date as the value of a datetime-local input (local time, minutes). */
function toLocalInput(date: Date) {
  const pad = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export default function ChatsPage({
  initialSelectedId,
  inShell = false,
  panel = false,
  onClose,
}: Props) {
  useStore();

  const state = useMutableState(() => ({
    selectionOverride: null as string | null,
    chooserOpen: false,
    // Group chats: the "New group" dialog (from the chooser) and the open chat's group info.
    newGroup: false,
    groupInfo: false,
    // The full-screen viewer of a chat photo or video.
    viewer: null as null | { messageId: string; index: number },
    peopleSearch: "",
    // Chat list actions: the archived view, an open dialog, the ⋯ / right-click menu.
    showArchived: false,
    dialog: null as null | { kind: "delete" | "mute" | "remind"; id: string },
    customReminder: "",
    menu: null as null | { id: string; anchor: { x: number; y: number }; opener: HTMLElement | null },
  }));
  const messageEdges = useAction(scrollEdges, {
    mode: "element",
    zIndex: 74,
    size: 32,
  });
  const refs = useRef({
    chooser: undefined as HTMLDialogElement | undefined,
    messagesElement: undefined as HTMLDivElement | undefined,
  }).current;
  let selected = demo.conversations.find(
    (chat) =>
      chat.id ===
      (state.selectionOverride ??
        initialSelectedId ??
        (inShell ? "" : demo.selectedChat)),
  );

  // Back goes where the chat was opened from (real history, lib/panels.ts): a profile's
  // "Message" returns to that profile; from the list, "Chats".
  const chatBackLabel = (panels.selected?.kind === "chat" && historyBackLabel()) || "Chats";

  // One list of all chats; the filter narrows it (lib/chat-filter.ts, evaluated on this device).
  const filtering = activeChatFilters(chatFilter);
  let conversations = demo.conversations.filter(
    (chat) =>
      chatMatches(chat, chatFilter.who, (id) => personById(id)) &&
      (!chatFilter.unread || chat.unread > 0) &&
      (!chatFilter.unanswered || isUnanswered(chat)) &&
      // Where you met counts too: "X-Sign" finds Dave (lib/chat-met.ts, on this device).
      matchesSearch(ui.search, chat.title, chat.messages.at(-1)?.text, chatMetAt(chat) ?? undefined),
  );
  const clearFilters = () => {
    chatFilter.who = "all";
    chatFilter.unread = false;
    chatFilter.unanswered = false;
  };

  const remoteChats = backend().chats;
  let people = demo.people.filter((person) =>
    (!remoteChats || (person.id.startsWith("acct:") && person.connected)) && `${person.name} ${person.handle}`
      .toLowerCase()
      .includes(state.peopleSearch.toLowerCase()),
  );

  // Pinned chats first; archived ones only in the "Archived chats" view.
  const archivedCount = conversations.filter((chat) => chat.archived).length;
  conversations = chatListOrder(conversations, state.showArchived);
  let recent = conversations.filter(
    (chat) => chat.pinned || chat.messages.at(-1)?.time !== "Monday",
  );

  let earlier = conversations.filter(
    (chat) => !chat.pinned && chat.messages.at(-1)?.time === "Monday",
  );
  const now = new Date();

  /** One chat action, from a swipe, a revealed button or the menu. */
  function act(chat: Conversation, action: ChatAction) {
    if (remoteChats && action === "delete") {
      notify("Chat deletion isn’t available for this conversation.");
      return;
    }
    if (action === "unread") {
      toggleUnread(chat);
    } else if (action === "pin") {
      chat.pinned = !chat.pinned;
    } else if (action === "archive") {
      const archiving = !chat.archived;
      chat.archived = archiving;
      if (archiving)
        notify("Chat archived", {
          label: "Undo",
          run: () => {
            chat.archived = false;
            saveDemo();
          },
        });
      else notify("Chat moved back to your chats");
    } else if (action === "mute" && isMuted(chat, now)) {
      chat.mutedUntil = null;
    } else {
      state.customReminder = chat.reminder ? toLocalInput(new Date(chat.reminder)) : "";
      state.dialog = { kind: action === "remind" ? "remind" : action === "mute" ? "mute" : "delete", id: chat.id };
      return;
    }
    saveDemo();
  }
  const dialogChat = state.dialog ? demo.conversations.find((chat) => chat.id === state.dialog!.id) : undefined;
  const menuChat = state.menu ? demo.conversations.find((chat) => chat.id === state.menu!.id) : undefined;
  function setReminder(chat: Conversation, at: Date | null) {
    // Asked here, in context (the first reminder), never on page load.
    if (at) void askNotificationPermission();
    state.dialog = null;
    notify(at ? `Reminder set for ${reminderLabel(at.toISOString(), new Date())}` : "Reminder cancelled");
    // Accounts: saved end-to-end encrypted for your other devices too.
    void setChatReminder(chat, at).catch((error: Error) => notify(friendlyError(error, "The reminder couldn’t be saved to your other devices.")));
  }
  function row(conversation: Conversation) {
    return (
      <ChatSwipeRow
        key={conversation.id}
        chat={conversation}
        now={now}
        onAction={(action) => act(conversation, action)}
        onMenu={(anchor, opener) => {
          swipeRows.openId = "";
          state.menu = { id: conversation.id, anchor, opener };
        }}
      >
        <ChatListItem
          conversation={conversation}
          compact={!!selected || (inShell && !!panels.selected)}
          selected={selected?.id === conversation.id}
          pinned={!!conversation.pinned}
          muted={isMuted(conversation, now)}
          unanswered={isUnanswered(conversation)}
          inCall={callInChat(conversation.id)}
          onOpen={() => select(conversation.id)}
        ></ChatListItem>
        {conversation.reminder ? (
          <button
            type="button"
            className="sc-chatspage row-reminder"
            aria-label={`Reminder ${reminderLabel(conversation.reminder, now)}. Edit or cancel`}
            onClick={() => act(conversation, "remind")}
          >
            <svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
              <path d="M12 21a2 2 0 0 0 2-2h-4a2 2 0 0 0 2 2zM18 16V11a6 6 0 0 0-12 0v5l-2 2h16z" />
            </svg>
            {reminderLabel(conversation.reminder, now)}
          </button>
        ) : null}
      </ChatSwipeRow>
    );
  }

  function select(id: string) {
    if (inShell || panel) {
      const chat = demo.conversations.find((c) => c.id === id);
      if (chat) {
        chat.unread = 0;
        saveDemo();
      }
      if (id) openPanel({ kind: "chat", id });
      else (onClose || closePanel)();
      return;
    }
    if (initialSelectedId !== undefined) state.selectionOverride = id;
    else demo.selectedChat = id;
    const chat = demo.conversations.find((c) => c.id === id);
    if (chat) chat.unread = 0;
    saveDemo();
  }

  function choose(person: Person) {
    if (remoteChats) {
      void remoteChats.create(person.id).then(select, (error: Error) => notify(error.message));
    } else {
      startChat(person);
      select(demo.selectedChat);
    }
    state.chooserOpen = false;
    state.peopleSearch = "";
  }

  // A sticker is its own message; its text ("Sticker: …") is what chat previews show.
  function send(text: string, sticker?: import("#lib/types").MessageSticker) {
    if (!selected) return;
    appendFixtureMessage(selected, text, sticker);
    saveDemo();
  }

  async function sendRemote(text: string, file?: File) {
    if (!selected || !remoteChats) return;
    try {
      await remoteChats.send(selected.id, text, file);
    } catch (error) {
      notify(friendlyError(error, (error as Error).message));
      throw error;
    }
    void remoteChats.read(selected.id).catch((error: Error) => notify(error.message));
  }

  /** Accounts and guests online: the sticker's id goes encrypted; the chat refreshes after. */
  async function sendSticker(sticker: import("#lib/types").MessageSticker) {
    if (!selected || !remoteChats?.sendSticker) return;
    try {
      await remoteChats.sendSticker(selected.id, sticker);
      await remoteChats.read(selected.id);
    } catch (error) {
      notify(friendlyError(error, "The sticker couldn’t be sent. Try again."));
    }
  }

  /**
   * Text with photos, videos and any other files, all in one message: photos and videos are
   * prepared on this device (sizes, thumbnails), files go as they are (up to 100 MB each); every
   * item is encrypted and uploaded in chunks (docs/specs/chat-media.md, chat-files.md). The demo
   * keeps them in this browser.
   */
  async function sendFiles(text: string, files: File[], prepared?: PreparedChatMedia[]) {
    if (!selected) return;
    const media = files.filter(isChatMediaFile);
    const others = files.filter((file) => !isChatMediaFile(file));
    if (!media.length && !others.length) {
      if (remoteChats) await sendRemote(text); else send(text);
      return;
    }
    let fileItems: PreparedChatFile[];
    try {
      fileItems = others.map(prepareChatFile);
    } catch (error) {
      notify((error as Error).message);
      throw error;
    }
    await sendItems(text, media, prepared, fileItems);
  }

  /** A recorded voice message (waveform and length computed on this device). */
  async function sendVoice(voice: PreparedChatFile) {
    await sendItems("", [], undefined, [voice]);
  }

  async function sendItems(caption: string, media: File[], prepared: PreparedChatMedia[] | undefined, fileItems: PreparedChatFile[]) {
    if (!selected) return;
    const chat = selected;
    // The bubble appears at once (square placeholders), then takes the real shapes.
    const ready = !media.length || prepared?.length === media.length;
    const pending: Message = {
      id: `sending-${crypto.randomUUID()}`, authorId: "me", text: caption,
      time: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }), sentAt: new Date().toISOString(),
      // Prepared in the composer: the real shapes and thumbnails at once (no jump).
      media: [
        ...(ready ? localChatMedia(prepared ?? []) : media.map((file) => ({ kind: /^video\//.test(file.type) ? "video" as const : "image" as const, width: 1, height: 1 }))),
        ...localChatMedia(fileItems),
      ],
      upload: { phase: ready ? "uploading" : "preparing", done: 0, total: 0 },
    };
    chat.messages = [...chat.messages, pending];
    let items: ChatItem[];
    try {
      // The composer prepared them already (thumbnails while you type); else prepare now.
      const visual = !media.length ? [] : prepared?.length === media.length ? prepared : await prepareChatMedia(media);
      items = [...visual, ...fileItems];
    } catch (error) {
      chat.messages = chat.messages.filter((m) => m.id !== pending.id);
      notify((error as Error).message || "These photos or videos couldn’t be prepared.");
      throw error;
    }
    if (!remoteChats) {
      // The demo: kept in this browser.
      const stored = await storeDemoChatMedia(items);
      // Same message (same id): the bubble stays in place and keeps its shape.
      chat.messages = chat.messages.map((m) => (m.id === pending.id ? { ...m, media: stored, upload: undefined } : m));
      saveDemo();
      return;
    }
    const local = localChatMedia(items);
    chat.messages = chat.messages.map((m) => (m.id === pending.id ? { ...m, media: local, upload: { phase: "uploading", done: 0, total: 0 } } : m));
    sendingMedia.set(pending.id, { chatId: chat.id, text: caption, items });
    void upload(pending.id);
  }

  /** Upload (or resume) the sender's pending media message and send it. */
  async function upload(pendingId: string) {
    const job = sendingMedia.get(pendingId);
    const chat = demo.conversations.find((entry) => entry.id === job?.chatId);
    if (!job || !chat || !remoteChats?.sendMedia) return;
    const patch = (upload: Message["upload"]) => {
      chat.messages = chat.messages.map((m) => (m.id === pendingId ? { ...m, upload } : m));
    };
    patch({ phase: "uploading", done: 0, total: 0 });
    try {
      const id = await remoteChats.sendMedia(chat.id, job.text, job.items, (done, total) =>
        patch(done >= total && total > 0 ? { phase: "sending", done, total } : { phase: "uploading", done, total }));
      const mine = chat.messages.find((m) => m.id === pendingId);
      if (mine?.media) adoptLocalChatMedia(chat.id, id, mine.media);
      sendingMedia.delete(pendingId);
      chat.messages = chat.messages.filter((m) => m.id !== pendingId);
      await remoteChats.read(chat.id);
    } catch (error) {
      patch({ phase: "failed", done: 0, total: 0, error: (error as Error).message });
      notify(friendlyError(error, "The message couldn’t be sent. Try again."));
    }
  }

  useEffect(() => {
    if (panel) return;
    void backend().refreshPeople?.().catch((error: Error) => notify(error.message));
  }, [panel]);

  const chatId = selected?.id;
  useEffect(() => {
    if (!remoteChats) return;
    let busy = false;
    let active = true;
    const refresh = async () => {
      if (busy || document.visibilityState === "hidden") return;
      busy = true;
      try {
        if (chatId) await remoteChats.read(chatId);
        else await remoteChats.refresh();
      } catch (error) {
        if (active) notify((error as Error).message);
      } finally {
        busy = false;
      }
    };
    void refresh();
    const timer = setInterval(() => void refresh(), 2000);
    return () => { active = false; clearInterval(timer); };
  }, [chatId, remoteChats]);

  // iPhone and iPad: the on-screen keyboard overlays the page and pans the visual viewport.
  // While the message field has focus and the keyboard is up, the chat pane takes exactly the
  // visible area (CSS `--vv-top`/`--vv-height`) and the tab bar steps aside, so the field sits
  // right above the keyboard.
  useEffect(() => {
    const viewport = window.visualViewport;
    if (!viewport || !chatId) return;
    const root = document.documentElement;
    // Written only while the keyboard is up and only when a value changes: root style writes on
    // every viewport scroll restyle the whole page (and the edge fades watch them).
    const sync = () => {
      const typing = !!document.activeElement?.closest(".composer");
      const open = typing && viewport.height < window.innerHeight - 120;
      if (root.hasAttribute("data-keyboard-open") !== open) root.toggleAttribute("data-keyboard-open", open);
      if (!open) return;
      const top = `${Math.round(viewport.offsetTop)}px`, height = `${Math.round(viewport.height)}px`;
      if (root.style.getPropertyValue("--vv-top") !== top) root.style.setProperty("--vv-top", top);
      if (root.style.getPropertyValue("--vv-height") !== height) root.style.setProperty("--vv-height", height);
    };
    viewport.addEventListener("resize", sync);
    viewport.addEventListener("scroll", sync);
    document.addEventListener("focusin", sync);
    document.addEventListener("focusout", sync);
    sync();
    return () => {
      viewport.removeEventListener("resize", sync);
      viewport.removeEventListener("scroll", sync);
      document.removeEventListener("focusin", sync);
      document.removeEventListener("focusout", sync);
      root.removeAttribute("data-keyboard-open");
    };
  }, [chatId]);

  // The shared plus button (app shell) opens the new-chat chooser via ?new=1.
  const page = usePage();
  useEffect(() => {
    if (panel || !page.url.searchParams.get("new")) return;
    state.chooserOpen = true;
    const url = new URL(page.url.href);
    url.searchParams.delete("new");
    void goto(url.pathname + url.search + url.hash, { replace: true, reset: false, shallow: true });
  }, [page.url.href]);

  // Opening a chat shows the newest message; a new message keeps you at the newest only when
  // you were already there or sent it. Reading older messages is never interrupted by a jump
  // (a sync that adds or replaces messages while you scroll back).
  const stick = useRef({ id: "", count: 0, first: "", fromBottom: 0 });
  // Older messages arriving above (a new device's archive): keep what you are reading in place.
  // Safari has no CSS scroll anchoring, so hold the distance from the bottom by hand.
  useLayoutEffect(() => {
    const list = refs.messagesElement;
    const first = selected?.messages[0]?.id ?? "";
    const prev = stick.current;
    if (list && prev.id === selected?.id && prev.first && first !== prev.first && prev.fromBottom > 120)
      list.scrollTop = list.scrollHeight - prev.fromBottom;
    stick.current.first = first;
  }, [selected?.id, selected?.messages[0]?.id]);
  useEffect(() => {
    const list = refs.messagesElement;
    if (!list) return;
    const measure = () => { stick.current.fromBottom = list.scrollHeight - list.scrollTop; };
    measure();
    list.addEventListener("scroll", measure, { passive: true });
    return () => list.removeEventListener("scroll", measure);
  }, [selected?.id, refs.messagesElement]);
  useEffect(() => {
    const id = selected?.id;
    const count = selected?.messages.length;
    if (!id || count === undefined) return;
    const list = refs.messagesElement;
    const opened = stick.current.id !== id;
    const nearBottom = !!list && list.scrollHeight - list.clientHeight - list.scrollTop < 120;
    const mine = selected?.messages.at(-1)?.authorId === "me";
    const grew = count > stick.current.count;
    stick.current = { ...stick.current, id, count };
    if (!opened && !(grew && (nearBottom || mine))) return;
    tick().then(() => {
      if (refs.messagesElement) refs.messagesElement.scrollTop = refs.messagesElement.scrollHeight;
    });
  }, [selected?.id, selected?.messages.length]);

  return (
    <>
      <div
        className={[
          "sc-chatspage",
          "chats-layout",
          !!selected ? "has-selection" : "",
          initialSelectedId !== undefined && !panel ? "standalone" : "",
          panel ? "panel-only" : "",
        ]
          .filter(Boolean)
          .join(" ")}
      >
        <aside
          aria-label={"Conversations"}
          className={["sc-chatspage", "conversation-list"]
            .filter(Boolean)
            .join(" ")}
        >
          <div
            className={["sc-chatspage", "list-heading"]
              .filter(Boolean)
              .join(" ")}
          >
            <h1 className={["sc-chatspage"].filter(Boolean).join(" ")}>
              {"Recent chats from"}
              <br className={["sc-chatspage"].filter(Boolean).join(" ")} />
              {"the past week"}
            </h1>
          </div>
          <FilterPanel section="chats" count={conversations.length} active={filtering > 0} activeCount={filtering} onReset={clearFilters}>
            <div role="tablist" aria-label="Show chats with" className="sc-chatspage tabs chat-who">
              {CHAT_WHO.map(({ id, label }) => (
                <button key={id} role="tab" aria-selected={chatFilter.who === id} onClick={() => (chatFilter.who = id)} className="sc-chatspage">
                  {label}
                </button>
              ))}
            </div>
            <div className={["sc-chatspage", "filter-row"].join(" ")}>
              <span className="sc-chatspage">
                {conversations.length}
                {" conversations"}
              </span>
              <span className="sc-chatspage filter-toggles">
              <button
                aria-pressed={chatFilter.unread}
                onClick={() => (chatFilter.unread = !chatFilter.unread)}
                className={["sc-chatspage", chatFilter.unread ? "active" : ""].filter(Boolean).join(" ")}
              >
                <Icon name={"chatFilter"}></Icon>
                {"Unread only"}
              </button>
              <button
                aria-pressed={chatFilter.unanswered}
                onClick={() => (chatFilter.unanswered = !chatFilter.unanswered)}
                className={["sc-chatspage", "unanswered-filter", chatFilter.unanswered ? "active" : ""].filter(Boolean).join(" ")}
              >
                <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M9 14 4 9l5-5" />
                  <path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11" />
                </svg>
                {"Unanswered"}
              </button>
              </span>
            </div>
          </FilterPanel>
          {filtering ? (
            <p role="status" className="sc-chatspage filtered-hint">
              <span>Filtered: {chatFilterLabel(chatFilter)}</span>
              <span aria-hidden="true"> · </span>
              <button type="button" className="sc-chatspage" onClick={clearFilters}>Clear</button>
            </p>
          ) : null}
          {state.showArchived ? (
            <div className="sc-chatspage archived-header">
              <button type="button" className="sc-chatspage archived-back" onClick={() => (state.showArchived = false)}>
                ‹ Chats
              </button>
              <h2 className="sc-chatspage">Archived chats</h2>
            </div>
          ) : archivedCount ? (
            <button type="button" className="sc-chatspage archived-entry" onClick={() => (state.showArchived = true)}>
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" strokeLinecap="round">
                <path d="M3 4h18v4H3zM5 8v12h14V8M10 12h4" />
              </svg>
              <span>Archived chats</span>
              <span className="sc-chatspage archived-count">{archivedCount}</span>
            </button>
          ) : null}
          <div
            className={["sc-chatspage", "chat-items"].filter(Boolean).join(" ")}
          >
            {recent.map((conversation) => row(conversation))}
          </div>
          {earlier.length ? (
            <>
              <h2
                className={["sc-chatspage", "older-heading"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Chats from the last month."}
                <br className={["sc-chatspage"].filter(Boolean).join(" ")} />
                {"Maybe a good idea to follow up?"}
              </h2>
              <div
                className={["sc-chatspage", "chat-items"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {earlier.map((conversation) => row(conversation))}
              </div>
            </>
          ) : null}
          {!conversations.length ? (
            <>
              <div
                className={["sc-chatspage", "empty"].filter(Boolean).join(" ")}
              >
                <h3 className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {(chatFilter.unread || chatFilter.unanswered) && chatFilter.who === "all"
                    ? "You’re all caught up."
                    : "No matching conversations."}
                </h3>
                <p className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {chatFilter.unanswered && chatFilter.who === "all"
                    ? "Chats waiting for your reply will appear here."
                    : chatFilter.unread && chatFilter.who === "all"
                    ? "Your unread chats will appear here."
                    : filtering ? "Clear the filter to see all your chats." : "Try another name, or start a new chat."}
                </p>
              </div>
            </>
          ) : null}
          {menuChat && state.menu ? (
            <ChatActionsMenu
              chat={menuChat}
              now={now}
              anchor={state.menu.anchor}
              opener={state.menu.opener}
              onAction={(action) => act(menuChat, action)}
              onClose={() => (state.menu = null)}
            />
          ) : null}
          {dialogChat && state.dialog?.kind === "delete" ? (
            <Modal aria-label={`Delete chat with ${dialogChat.title}?`} onClose={() => (state.dialog = null)} className="sc-chatspage modal chat-action-dialog">
              <h2 className="sc-chatspage">Delete chat with {dialogChat.title}?</h2>
              <p className="sc-chatspage">The conversation is removed from this device. This can’t be undone.</p>
              <div className="sc-chatspage dialog-actions">
                <button type="button" className="sc-chatspage button outline" onClick={() => (state.dialog = null)}>
                  Cancel
                </button>
                <button
                  type="button"
                  className="sc-chatspage button danger"
                  onClick={() => {
                    demo.conversations = demo.conversations.filter((chat) => chat.id !== dialogChat.id);
                    state.dialog = null;
                    saveDemo();
                    notify("Chat deleted");
                  }}
                >
                  Delete
                </button>
              </div>
            </Modal>
          ) : null}
          {dialogChat && state.dialog?.kind === "mute" ? (
            <Modal aria-label={`Mute ${dialogChat.title}`} onClose={() => (state.dialog = null)} className="sc-chatspage modal chat-action-dialog">
              <h2 className="sc-chatspage">Mute {dialogChat.title}</h2>
              <div className="sc-chatspage choice-list">
                {MUTE_CHOICES.map((choice) => (
                  <button
                    key={choice.id}
                    type="button"
                    className="sc-chatspage choice"
                    onClick={() => {
                      dialogChat.mutedUntil = muteUntil(choice.id, new Date());
                      state.dialog = null;
                      saveDemo();
                      notify(choice.id === "always" ? "Chat muted" : `Chat muted for ${choice.label}`);
                    }}
                  >
                    {choice.label}
                  </button>
                ))}
              </div>
              <button type="button" className="sc-chatspage button outline" onClick={() => (state.dialog = null)}>
                Cancel
              </button>
            </Modal>
          ) : null}
          {dialogChat && state.dialog?.kind === "remind" ? (
            <Modal aria-label={`Remind me about ${dialogChat.title}`} onClose={() => (state.dialog = null)} className="sc-chatspage modal chat-action-dialog">
              <h2 className="sc-chatspage">Remind me about {dialogChat.title}</h2>
              {dialogChat.reminder ? <p className="sc-chatspage">Set for {reminderLabel(dialogChat.reminder, now)}.</p> : null}
              <div className="sc-chatspage choice-list">
                {REMIND_CHOICES.map((choice) => (
                  <button key={choice.id} type="button" className="sc-chatspage choice" onClick={() => setReminder(dialogChat, remindAt(choice.id, new Date()))}>
                    {choice.label}
                  </button>
                ))}
              </div>
              <form
                className="sc-chatspage custom-reminder"
                onSubmit={(event) => {
                  event.preventDefault();
                  const at = new Date(state.customReminder);
                  if (!state.customReminder || Number.isNaN(at.getTime()) || at <= new Date()) {
                    notify("Choose a time in the future.");
                    return;
                  }
                  setReminder(dialogChat, at);
                }}
              >
                <label className="sc-chatspage">
                  Custom date and time
                  <input type="datetime-local" value={state.customReminder} min={toLocalInput(new Date())} onChange={(event) => (state.customReminder = event.currentTarget.value)} />
                </label>
                <button type="submit" className="sc-chatspage button primary">
                  Set reminder
                </button>
              </form>
              <div className="sc-chatspage dialog-actions">
                {dialogChat.reminder ? (
                  <button type="button" className="sc-chatspage button outline" onClick={() => setReminder(dialogChat, null)}>
                    Cancel reminder
                  </button>
                ) : null}
                <button type="button" className="sc-chatspage button outline" onClick={() => (state.dialog = null)}>
                  Close
                </button>
              </div>
            </Modal>
          ) : null}
        </aside>
        <section
          aria-label={
            selected
              ? `Conversation with ${selected.title}`
              : "Choose a conversation"
          }
          className={["sc-chatspage", "conversation"].filter(Boolean).join(" ")}
        >
          {selected ? (
            <>
              <header
                className={["sc-chatspage", "chat-header"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <button
                  aria-label={chatBackLabel === "Chats" ? "Back to chats" : `Back to ${chatBackLabel}`}
                  onClick={() => select("")}
                  className={["sc-chatspage", "back-chat"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <Icon name={"back"}></Icon>
                  <span className={["sc-chatspage"].filter(Boolean).join(" ")}>
                    {chatBackLabel}
                  </span>
                </button>
                <a
                  href={sectionHref("people", {
                    query: {
                      person: selected.personIds[0],
                      panel: `profile:${selected.personIds[0]}`,
                    },
                  })}
                  aria-label={isGroup(selected) ? `Group info for ${selected.title}` : undefined}
                  onClick={(e) => {
                    if (isGroup(selected!)) {
                      e.preventDefault();
                      state.groupInfo = true;
                      return;
                    }
                    if (panel) {
                      e.preventDefault();
                      openPanel({
                        kind: "profile",
                        id: selected!.personIds[0],
                      });
                    }
                  }}
                  className={["sc-chatspage", "partner"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <img
                    src={chatAvatar(selected)}
                    alt={""}
                    className={["sc-chatspage"].filter(Boolean).join(" ")}
                  />
                  <span className={["sc-chatspage"].filter(Boolean).join(" ")}>
                    <strong
                      className={["sc-chatspage"].filter(Boolean).join(" ")}
                    >
                      {selected.title}
                    </strong>
                    <small
                      className={["sc-chatspage"].filter(Boolean).join(" ")}
                    >
                      {isGroup(selected) ? (
                        `${selected.personIds.length + 1} members · Group info`
                      ) : chatMetAt(selected) ? (
                        <>
                          <span className="sc-chatspage met">Met at {chatMetAt(selected)}</span>
                          <span className="sc-chatspage view-profile"> · View profile</span>
                        </>
                      ) : "View profile"}
                    </small>
                  </span>
                </a>
                {!isGroup(selected) ? (
                  calls.minimized && callInChat(selected.id) ? (
                    <CallHeaderControl call={calls.current!} />
                  ) : (
                    <span className="sc-chatspage chat-calls">
                      <button
                        type="button"
                        className="sc-chatspage chat-call"
                        aria-label={`Voice call with ${selected.title}`}
                        title="Voice call"
                        disabled={!!calls.current && calls.current.phase !== "ended"}
                        onClick={() => void startCall(selected!.id, "audio")}
                      >
                        <CallIcon name="phone" size={22} />
                      </button>
                      <button
                        type="button"
                        className="sc-chatspage chat-call"
                        aria-label={`Video call with ${selected.title}`}
                        title="Video call"
                        disabled={!!calls.current && calls.current.phase !== "ended"}
                        onClick={() => void startCall(selected!.id, "video")}
                      >
                        <CallIcon name="video" size={22} />
                      </button>
                    </span>
                  )
                ) : null}
              </header>
              <div
                id={"chat-messages"}
                aria-live={"polite"}
                aria-relevant={"additions"}
                role={"log"}
                aria-label={"Messages"}
                className={["sc-chatspage", "messages"]
                  .filter(Boolean)
                  .join(" ")}
                ref={(node) => {
                  refs.messagesElement = node ?? undefined;
                  messageEdges(node);
                }}
              >
                <p
                  className={["sc-chatspage", "device-note"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {remoteChats ? "End-to-end encrypted conversation" : "Demo conversation · saved on this device"}
                </p>
                {selected.group?.pending ? (
                  <p role="status" className="sc-chatspage device-note group-pending">
                    This device is being added to the group. Open SocialHub on one of your other devices, or wait for an admin.
                  </p>
                ) : null}
                {selected.messages.length ? (
                  selected.messages.map((message, __index) => message.call ? (
                    <CallLine key={message.id} message={message} />
                  ) : message.system ? (
                    <p key={message.id} className="sc-chatspage system-line" data-system={message.system.type}>
                      {systemText(message.system, message.authorId)}
                      <time className="sc-chatspage">{message.time}</time>
                    </p>
                  ) : (
                    <Fragment key={message.id}>
                      <MessageBubble
                        chatId={selected.id}
                        message={message}
                        own={message.authorId === "me"}
                        media={message.media?.length ? (
                          <>
                            <ChatMediaGrid chat={selected} message={message}
                              onOpen={(index) => (state.viewer = { messageId: message.id, index })}
                              onRetry={message.upload?.phase === "failed" ? () => void upload(message.id) : undefined} />
                            <ChatFiles chat={selected} message={message}
                              onOpen={(index) => (state.viewer = { messageId: message.id, index })}
                              onRetry={message.upload?.phase === "failed" ? () => void upload(message.id) : undefined} />
                          </>
                        ) : undefined}
                        authorName={
                          isGroup(selected)
                            ? personById(message.authorId).name
                            : undefined
                        }
                      ></MessageBubble>
                      {message.attachment && remoteChats ? (
                        <button className="button outline" onClick={() => {
                          void remoteChats.download(selected.id, message.id, message.attachment!)
                            .catch((error: Error) => notify(error.message));
                        }}>Download {message.attachment}</button>
                      ) : null}
                    </Fragment>
                  ))
                ) : (
                  <>
                    <div
                      className={["sc-chatspage", "empty welcome"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      <h2
                        className={["sc-chatspage"].filter(Boolean).join(" ")}
                      >
                        {"Start with a hello."}
                      </h2>
                      <p className={["sc-chatspage"].filter(Boolean).join(" ")}>
                        {isGroup(selected) ? "This is the beginning of the group “" : "This is the beginning of your conversation with "}
                        {selected.title}
                        {isGroup(selected) ? "”." : "."}
                      </p>
                    </div>
                  </>
                )}
              </div>
              <Fragment key={selected.id}>
                <MessageComposer onSend={send} onSendFile={sendFiles} onSendVoice={sendVoice} voiceChat={{ id: selected.id, title: selected.title }}
                  prepareMedia={(file, progress) => prepareChatMedia([file], progress).then(([item]) => item)}
                  attachLockedReason={REAL_BACKEND && !(backend().canAttachFiles?.() ?? true) ? "Create a free account to send photos and files" : undefined} onSticker={(sticker) => (remoteChats?.sendSticker ? void sendSticker(sticker) : send(`Sticker: ${sticker.alt}`, sticker))}></MessageComposer>
              </Fragment>
            </>
          ) : (
            <>
              <div
                className={["sc-chatspage", "choose-conversation"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <h2 className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {"Choose a conversation"}
                </h2>
                <button
                  onClick={() => (state.chooserOpen = true)}
                  className={["sc-chatspage", "button primary"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"Start a conversation"}
                </button>
                <small className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {remoteChats ? "Choose a connection to start an encrypted conversation." : "Demo conversations are saved on this device."}
                </small>
              </div>
            </>
          )}
        </section>
      </div>
      {state.chooserOpen ? (
        <Modal
          aria-labelledby={"new-chat-title"}
          onClose={() => (state.chooserOpen = false)}
          className={["sc-chatspage"].filter(Boolean).join(" ")}
        >
          <div
            className={["sc-chatspage", "dialog-heading"]
              .filter(Boolean)
              .join(" ")}
          >
            <h2
              id={"new-chat-title"}
              className={["sc-chatspage"].filter(Boolean).join(" ")}
            >
              {"Say hello to someone"}
            </h2>
            <button
              aria-label={"Close people chooser"}
              onClick={() => (state.chooserOpen = false)}
              className={["sc-chatspage", "close"].filter(Boolean).join(" ")}
            >
              {"×"}
            </button>
          </div>
          {canCreateGroups() ? (
            <button
              type="button"
              className="sc-chatspage new-group-entry"
              onClick={() => {
                state.chooserOpen = false;
                state.newGroup = true;
              }}
            >
              <span className="sc-chatspage new-group-icon" aria-hidden="true">
                <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><circle cx="9" cy="8" r="3.2" /><path d="M3.5 19c.6-3.2 2.9-5 5.5-5s4.9 1.8 5.5 5M18 8v6M15 11h6" /></svg>
              </span>
              <span className="sc-chatspage">
                <strong className="sc-chatspage">New group</strong>
                <small className="sc-chatspage">Chat with several people you’ve met</small>
              </span>
            </button>
          ) : (
            <p className="sc-chatspage new-group-locked">Create an account to start group chats. You can still join groups you’re added to.</p>
          )}
          <label
            className={["sc-chatspage", "people-search"]
              .filter(Boolean)
              .join(" ")}
          >
            {"Search your people"}
            <input
              placeholder={"Name or username"}
              value={state.peopleSearch}
              onChange={(event) => {
                state.peopleSearch = event.currentTarget.value;
              }}
              className={["sc-chatspage"].filter(Boolean).join(" ")}
            />
          </label>
          <div
            className={["sc-chatspage", "people-options"]
              .filter(Boolean)
              .join(" ")}
          >
            {people.length ? (
              people.map((person, __index) => (
                <Fragment key={__index}>
                  <button
                    onClick={() => choose(person)}
                    className={["sc-chatspage"].filter(Boolean).join(" ")}
                  >
                    <img
                      src={avatarSrc(person)}
                      alt={""}
                      className={["sc-chatspage"].filter(Boolean).join(" ")}
                    />
                    <span
                      className={["sc-chatspage"].filter(Boolean).join(" ")}
                    >
                      <strong
                        className={["sc-chatspage"].filter(Boolean).join(" ")}
                      >
                        {person.name}
                      </strong>
                      <small
                        className={["sc-chatspage"].filter(Boolean).join(" ")}
                      >
                        {"@"}
                        {person.handle}
                      </small>
                    </span>
                    <span
                      aria-hidden={"true"}
                      className={["sc-chatspage", "open-arrow"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {"↗"}
                    </span>
                  </button>
                </Fragment>
              ))
            ) : (
              <>
                <p
                  className={["sc-chatspage", "empty"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"No people match that search."}
                </p>
              </>
            )}
          </div>
        </Modal>
      ) : null}
      {state.newGroup ? (
        <NewGroupDialog
          people={groupCandidates("")}
          onCreate={(name, ids, photo) => groups().create(name, ids, photo)}
          onCreated={(id) => {
            state.newGroup = false;
            select(id);
          }}
          onClose={() => (state.newGroup = false)}
        />
      ) : null}
      {selected && state.viewer ? (
        <ChatMediaViewer chat={selected} messageId={state.viewer.messageId} index={state.viewer.index} onClose={() => (state.viewer = null)} />
      ) : null}
      {selected && state.groupInfo && isGroup(selected) ? (
        <GroupInfo
          chat={selected}
          person={(id) => personById(id)}
          candidates={groupCandidates("", selected.personIds)}
          muted={isMuted(selected, now)}
          onMute={(choice) => {
            selected!.mutedUntil = choice ? muteUntil(choice, new Date()) : null;
            saveDemo();
            notify(!choice ? "Notifications on" : choice === "always" ? "Chat muted" : `Chat muted for ${MUTE_CHOICES.find((c) => c.id === choice)!.label}`);
          }}
          onAdd={(ids) => groups().add(selected!.id, ids)}
          onRemove={(id) => groups().remove(selected!.id, id)}
          onSetAdmin={(id, admin) => groups().setAdmin(selected!.id, id, admin)}
          onRename={(name) => groups().rename(selected!.id, name)}
          onSetPhoto={(photo) => groups().setPhoto(selected!.id, photo)}
          onLeave={async () => {
            const title = selected!.title;
            await groups().leave(selected!.id);
            state.groupInfo = false;
            select("");
            notify(`You left “${title}”`);
          }}
          onOpenProfile={(id) => {
            state.groupInfo = false;
            if (panel || inShell) openPanel({ kind: "profile", id });
            else void goto(sectionHref("people", { query: { person: id, panel: `profile:${id}` } }));
          }}
          onClose={() => (state.groupInfo = false)}
        />
      ) : null}
    </>
  );
}
