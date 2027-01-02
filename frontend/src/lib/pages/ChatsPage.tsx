import BottomSheet from "#lib/components/BottomSheet";
import { messageDay, messageTime } from "#lib/message-presentation";
import { REFINED } from "#lib/refined";
import Lucide from "#lib/components/Lucide";
import PaneClose from "#lib/components/PaneClose";
import RoundButton from "#lib/components/RoundButton";
import SectionHeader from "#lib/components/SectionHeader";
import "./ChatsRefined.css";
import { demoSchedules } from "#lib/scheduled-messages";
import { appendFixtureMessage } from "#lib/fixture-messages";
import { matchesSearch } from "#lib/search-text";
import { saveMetPlace } from "#lib/met-place";
import { useMetOpening } from "#lib/met-opening";
import MetSheet from "#lib/components/MetSheet";
import { chatMeetingPlace, chatMetAt } from "#lib/chat-met";
import { backend, REAL_BACKEND } from "#lib/backend";
import { errorCode, friendlyError } from "#lib/backend/errors";
import { setChatMute } from "#lib/notification-settings";
import FilterPanel from "#lib/components/FilterPanel";
import { CHAT_WHO, activeChatFilters, chatFilter, chatFilterLabel, chatMatches, type ChatWho } from "#lib/chat-filter";
import ChoicePills from "#lib/components/ChoicePills";
import { FilterRow } from "#lib/components/FilterParts";
import type { LucideName } from "#lib/components/Lucide";
import {
  Fragment,
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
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
  untrack,
} from "./page-state";
import "./ChatsPage.css";
import { readingPosition, useChatWindow } from "./use-chat-window";
import Icon from "#lib/components/Icon";
import CallIcon from "#lib/components/CallIcons";
import CallLine from "#lib/components/CallLine";
import CallCard from "#lib/components/CallCard";
import type { ChatEntry } from "#lib/calls/call-card";
import { useChatPresentation } from "./chat-window-presentation";
import { focusSummaries, messageSummaryPart, SharedSummaries, summaryKey } from "#lib/summaries";

import ReadAloudApp from "#lib/components/ReadAloudApp";
import SpeakNewMessages from "#lib/components/SpeakNewMessages";
import { canSpeakMessage, speakChatMessages, useSpeakingMessage } from "#lib/chat-speech";
import { callInChat, callRunningIn, calls, joinCall, joinableCall, startCall } from "#lib/calls/state";
import { callLockedReason } from "#lib/calls/met";
import JoinCallButton from "#lib/components/JoinCallButton";
import { CallHeaderControl } from "#lib/components/CallPill";
import { scrollEdges } from "#lib/scrollEdges";
import { sectionHref } from "#lib/navigation";
import { goto, usePage } from "#lib/router";
import { panels, openPanel, closePanel, historyBackLabel } from "#lib/panels";
import { demo, ui, notify, personById, saveDemo, startChat } from "#lib/demo";
import { lastSeenLine } from "#lib/last-seen";
import { reopenScanChat, scanDraft } from "#lib/scan-chats";
import type { Person } from "#lib/types";
import ChatListItem from "#lib/components/ChatListItem";
import CatchUpCard from "#lib/components/CatchUpCard";
import PhotoQuestionCard from "#lib/components/PhotoQuestionCard";
import { ProtectAccountHost } from "#lib/components/AccountProtection";
import ActionIcon from "#lib/components/ActionIcon";
import CommunityChatRow from "#lib/components/CommunityChatRow";
import CommunityDetailSheet from "#lib/components/CommunityDetailSheet";
import { communityMediaProtected } from "#lib/components/ChatPhotoProtection";
import { CommunityReviewNotice } from "#lib/components/CommunityReviewSettings";
import CommunityCreateSheet from "#lib/components/CommunityCreateSheet";
import ChatSwipeRow, { swipeRows } from "#lib/components/ChatSwipeRow";
import ChatActionsMenu from "#lib/components/ChatActionsMenu";
import {
  MUTE_CHOICES,
  REMIND_CHOICES,
  chatListOrder,
  isEarlierChat,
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
import { showingVoiceChat, useVoicePlace, useVoicePlayback, voiceJumpDone } from "#lib/voice-playback";
import MessageBubble from "#lib/components/MessageBubble";
import { messagePlace, type ChatPlace } from "#lib/chat-place";
import PictureQuote from "#lib/components/PictureQuote";
import { clearPictureReplyDraft, draftLabel, pictureReplyDrafts, pictureReplyLabel } from "#lib/picture-reply";
import type { PictureReply } from "#lib/backend/types";
import MessageComposer, { type MessageDraft } from "#lib/components/MessageComposer";
import RequestComposer from "#lib/components/RequestComposer";
import { isRequestChat, REQUEST_CHAT_PREFIX, syncRequestChats } from "#lib/request-chats";
import { avatarSrc } from "#lib/media";
import NewGroupDialog from "#lib/components/NewGroupDialog";
import GroupInfo from "#lib/components/GroupInfo";
import GroupChatTop from "#lib/components/GroupChatTop";
import LinkChatTop from "#lib/components/LinkChatTop";
import { askedToMeet, incomingMetRequest } from "#lib/link-chats";
import { pollSocial } from "#lib/social";
import { useGuestAccount } from "#lib/backend/guest";
import { loadPlanLimits, planLimits, sendsFilesAsGuest } from "#lib/plan-limits";
import { GroupInvite } from "#lib/components/GroupInviteLink";
import { canCreateGroups, canStartGroups, groupMax, startGroupMax, chatAvatar, groupCandidates, groups, isGroup, isGroupAdmin, recentGroupCandidates, systemText } from "#lib/group-chats";
import ChatMediaGrid from "#lib/components/ChatMediaGrid";
import ChatMediaViewer from "#lib/components/ChatMediaViewer";
import { adoptLocalChatMedia, isChatMediaFile, localChatMedia, prepareChatMedia, storeDemoChatMedia, type ChatItem, type PreparedChatMedia } from "#lib/chat-media";
import { makeDocumentPreview } from "#lib/document-preview";
import { prepareChatFile, type PreparedChatFile } from "#lib/chat-files";
import { fitToPlan } from "#lib/file-limit";
import { VideoCanceled } from "#lib/post-video";
import { transcribeHere } from "#lib/voice-transcripts";
import ChatFiles from "#lib/components/ChatFiles";
import ChatCallButton from "#lib/components/ChatCallButton";
import ChatInfo from "#lib/components/ChatInfo";
import ChatStart from "#lib/components/ChatStart";
import DisappearingPicker from "#lib/components/DisappearingPicker";
import { canChangeDisappearing, disappearingTopLine, disappearingAdminsOnly, pruneExpired, setDemoDisappearing, stampDemoChat } from "#lib/disappearing";
import { blockFromChat, isBlocked, unblockPerson } from "#lib/blocks";
import type { ChatMedia, ChatMediaPolicy, LinkPreview, Message, MessageAction, MessageMention, SharedItem } from "#lib/types";
import { applyReaction } from "#lib/chat-reactions";
import { applyFixtureMessageAction } from "#lib/fixture-messages";
import { deletePhoto } from "#lib/photo-store";
import { ChatMessageActions, ChatMessageDialog, isUnsent, MediaExpiryTile, Quote } from "#lib/components/ChatMessageActions";
import { applyMediaRefills, forgetChatMedia, pruneChatMedia, waitingForRefills } from "#lib/chat-media";
import { dismissKeepNote, keepNote, mediaSync, showsAvailability } from "#lib/media-sync";
import MediaKeepNote from "#lib/components/MediaKeepNote";
import { reducedMotion } from "#lib/motion";
import { t, useLanguage } from "#lib/i18n";
import ReportDialog from "#lib/components/ReportDialog";
import { formatTime } from "#lib/i18n/format";
import { senderColorSlots } from "#lib/message-presentation";
import { chatCandidates } from "#lib/chat-candidates";
import { encryptionSentence, UPGRADE_HINT } from "#lib/encryption-label";
import { chatListLoading, chatListStatus } from "#lib/chat-list-status";
import ChatListSkeleton from "#lib/components/ChatListSkeleton";
import MessageStatus from "#lib/components/MessageStatus";
import { receiptLabel } from "#lib/chat-receipts";
import NotificationAskBanner from "#lib/components/NotificationAskBanner";
import HistoryBanner from "#lib/components/HistoryBanner";
import HistorySetup from "#lib/components/HistorySetup";
import { historyPrompt, historySetupDone } from "#lib/history-prompt";
import { askAt, bannerTurnOn, closeAskBanner, showsAskBanner } from "#lib/notification-ask-flow";
import { OfflineBanner } from "../components/OfflineBanner";
import { closeChatNotifications } from "#lib/notification-cleanup";
import { chatReadAt, connectivity, offlineChatNotice } from "../offline";

/** Prepared items of the sender's own messages still sending (for Retry), by message id. */
const sendingMedia = new Map<string, { chatId: string; text: string; items: ChatItem[]; media: ChatMedia[]; submitted: boolean; controller: AbortController; expiry?: ChatMediaPolicy; replyTo?: string }>();
/** Text and sticker messages on their way, by their local id (= the message's id). */
const sendingText = new Map<string, { chatId: string; text: string; controller: AbortController; file?: File; replyTo?: string; linkPreview?: LinkPreview; sticker?: import("#lib/types").MessageSticker; mentions?: MessageMention[]; pictureReply?: PictureReply; place?: ChatPlace; shared?: SharedItem }>();
interface Props {
  initialSelectedId?: string;
  inShell?: boolean;
  panel?: boolean;
  onClose?: () => void;
}

/** A message with "\n" line breaks as text and <br> elements (the list headings). */
function withBreaks(text: string) {
  return text.split("\n").flatMap((line, i) => (i ? [<br key={i} className="sc-chatspage" />, line] : [line]));
}

/** A Date as the value of a datetime-local input (local time, minutes). */
function toLocalInput(date: Date) {
  const pad = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

// In-memory only. A detail pane can unmount on a tab switch or when another pane takes its place.
type ReactionAction = Extract<MessageAction, { kind: "react" }>;

const chatDrafts = new Map<string, MessageDraft>();
const chatScrolls = new Map<string, { top: number; atBottom: boolean; anchor?: { id: string; offset: number } }>();

/** The chat "Reply" was pressed for; its page puts the cursor in the message field once. */
let replyFocus = "";
/** When an entry of the open chat was sent (a call: when it started). */
const entrySentAt = (entry: ChatEntry) => entry.kind === "message" ? entry.message.sentAt
  : (entry.card.started ?? entry.card.ended ?? entry.card.transcript)?.sentAt;
const WHO_ICONS: Record<ChatWho, LucideName> = { all: "message-circle", close: "heart", met: "heart-handshake", groups: "users" };
/** Its day; a demo message without a date has only words for it ("Yesterday"). */
const entryDay = (entry: ChatEntry, now: number) => messageDay(entrySentAt(entry), now)
  ?? (entry.kind === "message" && !/\d/.test(entry.message.time) ? entry.message.time : undefined);

export default function ChatsPage({
  initialSelectedId,
  inShell = false,
  panel = false,
  onClose,
}: Props) {
  useStore();
  useLanguage();
  const guestAccount = useGuestAccount();
  const signupForFiles = guestAccount && !sendsFilesAsGuest() ? () => guestAccount("signup", { reason: t("chats.attachLockedGuest") }) : undefined;
  const pinDescriptionId = useId();
  const [showLatest, setShowLatest] = useState(false);
  const [joinedCommunities, setJoinedCommunities] = useState<{ id: string; title: string }[]>([]);
  const [communityRefresh, setCommunityRefresh] = useState(0);
  const communities = backend().communities;
  useEffect(() => {
    if (!communities || panel || !canCreateGroups()) return;
    let active = true;
    void communities.mine().then(rows => { if (active) setJoinedCommunities(rows); }).catch(() => {});
    return () => { active = false; };
  }, [communities, panel, communityRefresh, demo.conversations.length, guestAccount]);

  const state = useMutableState(() => ({
    selectionOverride: null as string | null,
    chooserOpen: false,
    // Group chats: the "New group" dialog (from the chooser) and the open chat's group info.
    newGroup: false,
    newCommunity: false,
    directChooser: false,
    communityId: inShell && !panel ? new URLSearchParams(location.search).get("community") : null,
    groupInfo: false,
    /** The full-screen chat info page ("…" in the header). */
    chatInfo: false,
    /** Disappearing messages picker (chat info or the line at the top of the chat). */
    disappearingPicker: false,
    /** "Where you met" (the pencil at the start of the chat). */
    metSheet: false,
    groupInvite: false,
    // The full-screen viewer of a chat photo or video.
    viewer: null as null | { messageId: string; index: number; once?: boolean; gallery?: Message[] },
    reply: null as Message | null,
    checked: null as Message[] | null,
    textSelection: null as string | null,
    reactions: [] as { token: symbol; chatId: string; action: ReactionAction }[],
    pinnedIndex: 0,
    reporting: null as null | { chatId: string; message: Message },
    messageDialog: null as null | {
      kind: "edit" | "forward" | "delete" | "clear" | "reaction";
      messages: Message[];
      emoji?: string;
    },
    peopleSearch: "",
    // Chat list actions: the archived view, an open dialog, the ⋯ / right-click menu.
    showArchived: false,
    /** "Bring your chat history" opened from the new-device banner. */
    historySetup: false,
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
  const setMessageList = useCallback((list: HTMLDivElement | null) => {
    refs.messagesElement = list ?? undefined;
    messageEdges(list);
  }, [refs, messageEdges]);
  const selected = demo.conversations.find(
    (chat) =>
      chat.id ===
      (state.selectionOverride ??
        initialSelectedId ??
        (inShell ? "" : demo.selectedChat)),
  );
  // The chat with someone just scanned lives on this device only: after a reload it is made again.
  const missingChat = selected ? "" : state.selectionOverride ?? initialSelectedId ?? "";
  useEffect(() => { if (missingChat) reopenScanChat(missingChat); }, [missingChat]);
  // What the plan allows, before somebody starts or fills a group or sends a file. Asked once this
  // device is known to the server, and again with each chat (the plan may have changed).
  const known = backend().privacy?.hasServerIdentity() ?? true;
  const isGuest = !!guestAccount;
  useEffect(() => { if (known) void loadPlanLimits(); }, [known, isGuest, selected?.id]);
  useEffect(() => { focusSummaries(selected?.id); }, [selected?.id]);
  const draft = useMemo(() => {
    if (!selected || !panel) return undefined;
    if (selected.request?.scan) return scanDraft(selected.request.personId);
    const existing = chatDrafts.get(selected.id);
    if (existing) return existing;
    const next: MessageDraft = { text: "", mentions: [] };
    chatDrafts.set(selected.id, next);
    return next;
  }, [selected?.id, panel]);
  // Notification ask (docs/specs/notification-permission.md): a chat opened that shows a message
  // from someone else is a "message" moment. Never on page load: a deep link to a chat opens it
  // without asking until the page was used.
  const fromOthers = !!selected?.messages.some((m) => m.authorId !== "me" && !m.system && !m.call);
  useEffect(() => {
    if (!selected || !fromOthers || !navigator.userActivation?.hasBeenActive) return;
    askAt("message", selected.title);
  }, [selected?.id, fromOthers]);
  const askBanner = showsAskBanner();

  // Back goes where the chat was opened from (real history, lib/panels.ts): a profile's
  // "Message" returns to that profile; from the list, "Chats".
  const historyLabel = panels.selected?.kind === "chat" ? historyBackLabel() : undefined;
  const chatBackLabel = historyLabel || t("common.chats");

  // One list of all chats; the filter narrows it (lib/chat-filter.ts, evaluated on this device).
  const filtering = activeChatFilters(chatFilter);
  let conversations = panel ? [] : demo.conversations.filter(
    (chat) =>
      // An unsent request chat stays out of the list until its first message goes.
      (chat.request?.state !== "draft" || chat.id === selected?.id) &&
      chatMatches(chat, chatFilter.who, (id) => personById(id)) &&
      (!chatFilter.unread || chat.unread > 0) &&
      (!chatFilter.unanswered || isUnanswered(chat)) &&
      // Where you met counts too: "X-Sign" finds Dave (lib/chat-met.ts, on this device).
      matchesSearch(ui.search, chat.title, chat.community?.title, chat.messages.at(-1)?.text, chatMetAt(chat) ?? undefined),
  );
  const clearFilters = () => {
    chatFilter.who = "all";
    chatFilter.unread = false;
    chatFilter.unanswered = false;
  };

  const remoteChats = backend().chats;
  const timeline = useChatWindow(selected, remoteChats, refs);
  const presentation = useChatPresentation(selected, timeline.rows, remoteChats);
  // No rows yet and no sync confirmed the list: skeleton rows, never "no chats".
  const listLoading = chatListLoading(demo.conversations.filter((chat) => !chat.request).length);
  const meetingPlace = selected && chatMeetingPlace(selected);
  const metOpening = useMetOpening(meetingPlace);
  // Real connections only (no demo filler), the newest not-yet-chatted first (lib/chat-candidates.ts).
  const people = state.chooserOpen
    ? chatCandidates(demo.people, demo.conversations, { search: state.peopleSearch, live: !!remoteChats })
    : [];

  // Pinned chats first; archived ones only in the "Archived chats" view.
  const archivedCount = conversations.filter((chat) => chat.archived).length;
  conversations = chatListOrder(conversations, state.showArchived);
  const communityChannels = new Map<string, Conversation[]>();
  const listEntries = conversations.filter((chat) => {
    const community = chat.community;
    if (!community) return true;
    const channels = communityChannels.get(community.id);
    if (channels) {
      channels.push(chat);
      return false;
    }
    communityChannels.set(community.id, [chat]);
    return true;
  });
  const waitingCommunities = !state.showArchived && !filtering ? joinedCommunities.filter(community =>
    !demo.conversations.some(chat => chat.community?.id === community.id) && matchesSearch(ui.search, community.title)) : [];
  const now = new Date();
  // Refined: chats waiting for your reply stand first as cards (pinned ones too), then this week.
  // Pinned chats stay at the very top, above the sections.
  const pinned = REFINED && !state.showArchived ? listEntries.filter((chat) => chat.pinned) : [];
  const yourTurn = REFINED && !state.showArchived ? listEntries.filter((chat) => !chat.pinned && !chat.community && !isGroup(chat) && !isEarlierChat(chat, now) && isUnanswered(chat)) : [];
  const recent = listEntries.filter((chat) => !isEarlierChat(chat, now) && !yourTurn.includes(chat) && !pinned.includes(chat));
  const earlier = listEntries.filter((chat) => isEarlierChat(chat, now));

  /** Mute or unmute: here at once, and for an account on every device and for pushes. */
  function saveMute(chat: Conversation, until: string | null, done?: string) {
    void setChatMute(chat, until).then(
      () => { if (done) notify(done); },
      (error: Error) => notify(friendlyError(error, t("chats.muteSaveError"))),
    );
  }

  /** One chat action, from a swipe, a revealed button or the menu. */
  function act(chat: Conversation, action: ChatAction) {
    if (remoteChats && !remoteChats.remove && action === "delete") {
      notify(t("chats.deleteUnavailable"));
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
        notify(t("chats.archived"), {
          label: t("chats.undo"),
          run: () => {
            chat.archived = false;
            saveDemo();
          },
        });
      else notify(t("chats.unarchived"));
    } else if (action === "mute" && isMuted(chat, now)) {
      saveMute(chat, null);
      return;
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
    notify(at ? t("chats.reminderSet", { when: reminderLabel(at.toISOString(), new Date()) }) : t("chats.reminderCancelled"));
    // Accounts: saved end-to-end encrypted for your other devices too.
    void setChatReminder(chat, at).catch((error: Error) => notify(friendlyError(error, t("chats.reminderSyncError"))));
  }
  // "Your turn": the round button opens the chat with the message field ready.
  function replyTo(conversation: Conversation) {
    replyFocus = conversation.id;
    select(conversation.id);
  }

  function row(conversation: Conversation) {
    const turn = REFINED && yourTurn.includes(conversation);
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
          inCall={callRunningIn(conversation.id)}
          turn={turn}
          onOpen={() => select(conversation.id)}
        ></ChatListItem>
        {turn ? <RoundButton icon="reply" label={t("chats.a11yReplyTo", { name: conversation.title })} tone="primary" size={48} iconSize={22}
          className="row-reply" onClick={() => replyTo(conversation)} /> : null}
        {conversation.reminder ? (
          <button
            type="button"
            className="sc-chatspage row-reminder"
            aria-label={t("chats.a11yReminderChip", { when: reminderLabel(conversation.reminder, now) })}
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

  function listRow(chat: Conversation) {
    const community = chat.community;
    const channels = community && communityChannels.get(community.id);
    if (!community || !channels) return row(chat);
    const latest = chat.messages.at(-1);
    return (
      <CommunityChatRow key={`community:${community.id}`} title={community.title}
        unread={channels.reduce((count, channel) => count + channel.unread, 0)}
        onOpen={backend().communities ? () => { state.communityId = community.id; } : undefined}
        photo={channels.find(channel => channel.title === "General")?.group?.photo}
        lastActivity={latest ? messagePlace(latest)?.name ?? latest.text : undefined}
        time={latest ? messageTime(latest, now.getTime()) : undefined}
        initialExpanded={channels.some((channel) => channel.id === selected?.id)}>
        {channels.map(row)}
      </CommunityChatRow>
    );
  }

  function select(id: string) {
    if (id && !id.startsWith(REQUEST_CHAT_PREFIX)) void remoteChats?.readLocal?.(id);
    state.chatInfo = false;
    if (inShell || panel) {
      if (id) openPanel({ kind: "chat", id });
      else (onClose || closePanel)();
      return;
    }
    if (initialSelectedId !== undefined) state.selectionOverride = id;
    else demo.selectedChat = id;
    saveDemo();
  }

  function choose(person: Person) {
    const existing = demo.conversations.find(chat => !chat.group && chat.personIds.includes(person.id));
    if (existing) {
      select(existing.id);
    } else if (remoteChats) {
      void remoteChats.create(person.id).then(select, (error: Error) => notify(friendlyError(error)));
    } else {
      startChat(person);
      select(demo.selectedChat);
    }
    state.chooserOpen = false;
    state.directChooser = false;
    state.peopleSearch = "";
  }

  const animatedSends = useRef(new Set<string>()).current;

  // A sticker is its own message; its text ("Sticker: …") is what chat previews show.
  function send(text: string, sticker?: import("#lib/types").MessageSticker, linkPreview?: LinkPreview, mentions?: MessageMention[], place?: ChatPlace, shared?: SharedItem) {
    if (!selected) return;
    markReplied();
    const message = appendFixtureMessage(selected, text, sticker, undefined, sticker ? undefined : state.reply?.id, linkPreview, mentions);
    message.place = place;
    if (shared) message.shared = shared;
    animatedSends.add(message.id);
    // A reply to a profile picture (docs/specs/profile-picture-history.md): the reference only.
    const draft = sticker || place || shared ? undefined : pictureReplyDrafts[selected.id];
    if (draft) {
      message.pictureReply = { owner: draft.owner, picture: draft.picture };
      clearPictureReplyDraft(selected.id);
    }
    if (!sticker) state.reply = null;
    saveDemo();
    askAt("message", selected.title);
  }

  /**
   * The message is in the chat the moment Send is tapped ("Sending…"), under the id the core then
   * sends it with; the server's copy takes the bubble's place (docs/specs/chat-sending.md).
   */
  function sendRemote(text: string, file?: File, linkPreview?: LinkPreview, mentions?: MessageMention[], sticker?: import("#lib/types").MessageSticker, place?: ChatPlace, shared?: SharedItem) {
    if (!selected || !remoteChats) return;
    markReplied();
    const id = crypto.randomUUID();
    const replyTo = sticker ? undefined : state.reply?.id;
    const draft = sticker || file || place || shared ? undefined : pictureReplyDrafts[selected.id];
    const pictureReply = draft ? { owner: draft.owner, picture: draft.picture } : undefined;
    if (draft) clearPictureReplyDraft(selected.id);
    const now = new Date();
    performance.mark(`socialhub:send:${id}`);
    animatedSends.add(id);
    selected.messages = [...selected.messages, {
      id, authorId: "me", text: sticker ? `Sticker: ${sticker.alt}` : text, replyTo, linkPreview, sticker, place,
      ...(shared ? { shared } : {}),
      ...(mentions?.length && !file ? { mentions } : {}),
      ...(pictureReply ? { pictureReply } : {}),
      ...(file ? { attachment: file.name } : {}),
      time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }), sentAt: now.toISOString(),
      upload: { phase: "sending", done: 0, total: 0 },
    }];
    if (!sticker) state.reply = null;
    sendingText.set(id, { chatId: selected.id, text, controller: new AbortController(), file, replyTo, linkPreview, sticker, mentions, pictureReply, place, shared });
    void deliver(id);
    askAt("message", selected.title);
  }

  /** Send (or Retry) one text or sticker message; its bubble shows where it is. */
  async function deliver(id: string) {
    const job = sendingText.get(id);
    const chat = demo.conversations.find((entry) => entry.id === job?.chatId);
    if (!job || !chat || !remoteChats) return;
    const patch = (upload: Message["upload"]) => {
      chat.messages = chat.messages.map((m) => (m.id === id ? { ...m, upload } : m));
    };
    patch({ phase: "sending", done: 0, total: 0 });
    try {
      if (job.sticker) await remoteChats.sendSticker?.(job.chatId, job.sticker, id, job.controller.signal);
      else await remoteChats.send(job.chatId, job.text, job.file, job.replyTo, job.linkPreview, job.mentions, id, job.controller.signal, job.pictureReply, job.shared, job.place);
      if (!sendingText.delete(id)) return;
      // Only if the server's copy isn't here yet (a poll may have brought it already).
      if (chat.messages.find((m) => m.id === id)?.upload) patch({ phase: "sent", done: 0, total: 0 });
      // Replying reads the chat: mark it read as soon as the own message has its sequence.
      void remoteChats.read(job.chatId).then(() => {
        const through = Math.max(0, ...chat.messages.map((m) => m.sequence ?? 0));
        if (through && document.visibilityState === "visible") return remoteChats.markRead?.(job.chatId, through).catch(() => {});
      }).catch((error: Error) => notify(friendlyError(error)));
    } catch (error) {
      if (!sendingText.has(id)) return;
      const reason = friendlyError(error, (error as Error).message);
      patch({ phase: "failed", done: 0, total: 0, error: reason });
    }
  }

  /** Accounts and guests online: the sticker's id goes encrypted; the chat refreshes after. */
  function sendSticker(sticker: import("#lib/types").MessageSticker) {
    if (!selected || !remoteChats?.sendSticker) return;
    sendRemote("", undefined, undefined, undefined, sticker);
  }

  /**
   * Text with photos, videos and any other files, all in one message: photos and videos are
   * prepared on this device (sizes, thumbnails), files go as they are (up to 100 MB each); every
   * item is encrypted and uploaded in chunks (docs/specs/chat-media.md, chat-files.md). The demo
   * keeps them in this browser.
   */
  async function sendFiles(text: string, files: File[], prepared?: PreparedChatMedia[], expiry?: ChatMediaPolicy) {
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
      notify(friendlyError(error));
      throw error;
    }
    await sendItems(text, media, prepared, fileItems, expiry, state.reply?.id);
    state.reply = null;
  }

  /** A recorded voice message (waveform and length computed on this device). */
  async function sendVoice(voice: PreparedChatFile) {
    await sendItems("", [], undefined, [voice]);
  }

  async function sendItems(caption: string, media: File[], prepared: PreparedChatMedia[] | undefined, fileItems: PreparedChatFile[], expiry?: ChatMediaPolicy, replyTo?: string) {
    if (!selected) return;
    if (signupForFiles) { signupForFiles(); return; }
    markReplied();
    const chat = selected;
    // The bubble appears at once (square placeholders), then takes the real shapes.
    const ready = !media.length || prepared?.length === media.length;
    const initialMedia = ready ? [] : localChatMedia(fileItems);
    const pending: Message = {
      id: crypto.randomUUID(), authorId: "me", text: caption, replyTo,
      ...(expiry ? { expiry: { policy: expiry, status: "sent" } } : {}),
      time: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }), sentAt: new Date().toISOString(),
      // Prepared in the composer: the real shapes and thumbnails at once (no jump).
      media: [
        ...(ready ? localChatMedia([...(prepared ?? []), ...fileItems]) : media.map((file) => ({ kind: /^video\//.test(file.type) ? "video" as const : "image" as const, width: 1, height: 1 }))),
        ...initialMedia,
      ],
      upload: { phase: ready ? "uploading" : "preparing", done: 0, total: 0 },
    };
    animatedSends.add(pending.id);
    chat.messages = [...chat.messages, pending];
    askAt("message", chat.title);
    let items: ChatItem[];
    try {
      // The composer prepared them already (thumbnails while you type); else prepare now.
      const visual = !media.length ? [] : prepared?.length === media.length ? prepared : await prepareChatMedia(media);
      for (const item of fileItems) {
        if (item.kind === "audio") continue;
        const result = await makeDocumentPreview(item.file, item.filename, item.mime, true).catch(() => undefined);
        if (result) Object.assign(item, result);
      }
      items = await fitToPlan([...visual, ...fileItems]);
    } catch (error) {
      if (!chat.messages.some(({ id }) => id === pending.id)) return;
      removePending(chat, pending);
      if (!(error instanceof VideoCanceled)) notify(friendlyError(error, t("chats.mediaPrepareError")));
      throw error;
    }
    if (!chat.messages.some(({ id }) => id === pending.id)) return;
    if (!remoteChats) {
      // The demo: kept in this browser.
      let stored: Awaited<ReturnType<typeof storeDemoChatMedia>>;
      try {
        stored = await storeDemoChatMedia(items);
      } catch {
        removePending(chat, pending);
        notify(t("chats.attachmentsStorageError"));
        throw new Error("storage_failed");
      }
      if (!chat.messages.some(({ id }) => id === pending.id)) {
        await Promise.all(stored.flatMap((item) => Object.values(item.stored ?? {}).filter((id): id is string => !!id)).map(deletePhoto));
        return;
      }
      releasePendingURLs(pending);
      // Same message (same id): the bubble stays in place and keeps its shape.
      chat.messages = chat.messages.map((m) => (m.id === pending.id ? { ...m, media: stored, sequence: Date.now(), upload: undefined } : m));
      saveDemo();
      return;
    }
    const reuse = ready && !fileItems.some((item) => item.thumbnail);
    if (!reuse) releasePendingURLs(pending);
    const local = reuse ? pending.media ?? [] : localChatMedia(items);
    chat.messages = chat.messages.map((m) => (m.id === pending.id ? { ...m, media: local, upload: { phase: "uploading", done: 0, total: 0 } } : m));
    sendingMedia.set(pending.id, { chatId: chat.id, text: caption, items, media: local, submitted: false, controller: new AbortController(), expiry, replyTo });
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
        patch(done >= total && total > 0 ? { phase: "sending", done, total } : { phase: "uploading", done, total }),
        { expiry: job.expiry, replyTo: job.replyTo, messageId: pendingId, signal: job.controller.signal,
          onSubmit: () => { job.submitted = true; } });
      if (job.controller.signal.aborted) return;
      if (!job.expiry) adoptLocalChatMedia(chat.id, id, job.media);
      else releasePendingURLs({ media: job.media });
      sendingMedia.delete(pendingId);
      chat.messages = chat.messages.filter((m) => m.id !== pendingId || !m.upload);
      await remoteChats.read(chat.id);
      const sent = chat.messages.find((message) => message.id === id);
      if (sent && !job.expiry) job.items.forEach((item, index) => {
        if (item.kind === "audio") void transcribeHere(chat, sent, index, item.file);
      });
    } catch (error) {
      if (job.controller.signal.aborted) return;
      patch({ phase: "failed", done: 0, total: 0, error: (error as Error).message });
      notify(friendlyError(error, t("chats.sendError")));
    }
  }

  // Disappearing messages (docs/specs/disappearing-messages.md): the demo stamps messages sent
  // while a chat's timer is on; every chat drops messages whose time is up (accounts: the core
  // and the server delete them too).
  useEffect(() => {
    const tick = window.setInterval(() => {
      let changed = false;
      for (const chat of demo.conversations) {
        if (!remoteChats) changed = stampDemoChat(chat) || changed;
        changed = pruneExpired(chat) || changed;
      }
      if (changed) saveDemo();
    }, 1000);
    return () => window.clearInterval(tick);
  }, [remoteChats]);

  function reportRefreshError(error: unknown) {
    const cached = chatListStatus.fromCache || demo.conversations.some(chat => !chat.request);
    if (cached && errorCode(error).includes("transport_failed")) return;
    notify(friendlyError(error));
  }

  useEffect(() => {
    if (panel) return;
    void backend().refreshPeople?.().catch(reportRefreshError);
  }, [panel]);

  const chatId = selected?.id;
  const openingChat = useRef<string | undefined>(undefined);
  const [unread, setUnread] = useState<{ chatId: string; first: string; through: Pick<Message, "id" | "sequence">; count: number }>();
  const firstUnread = unread?.chatId === chatId ? unread?.first : undefined;
  const [unreadSpoken, setUnreadSpoken] = useState<typeof unread>();
  const [speechUnavailable, setSpeechUnavailable] = useState(false);
  const spokenMessage = useSpeakingMessage(chatId);
  const playback = useVoicePlayback();
  const playingMessage = spokenMessage
    ?? (playback.current?.chatId === chatId ? playback.current?.messageId : undefined);

  function speak(chat: Conversation, first: Message, through?: Pick<Message, "id" | "sequence">) {
    const page = !chat.request && remoteChats?.page;
    const start = chat.messages.findIndex(({ id }) => id === first.id);
    // For a paged chat, the displayed window can have gaps. Follow the journal from this row.
    const rows = page || start < 0 ? [first] : chat.messages.slice(start);
    speakChatMessages(chat, rows, () => {
      if (through) setUnreadSpoken(undefined);
      setSpeechUnavailable(true);
    },
      page ? (after) => page(chat.id, { after, limit: 40 }) : undefined, through);
  }

  /** Sending a message is reading the chat: the unread divider and "Speak new messages" go away. */
  function markReplied() {
    if (!selected) return;
    openingChat.current = selected.id;
    selected.unread = 0;
    setUnread(undefined);
    setUnreadSpoken(undefined);
  }

  /** `synced` false: only this device's copy has been read, so finding nothing new decides nothing yet. */
  async function captureUnread(chat: Conversation, synced = true) {
    if (openingChat.current === chat.id) return;
    openingChat.current = chat.id;
    if (!chat.unread && chat.deviceReadThrough === undefined) { setUnread(undefined); return; }
    const incoming = chat.messages.filter((message) =>
      message.authorId !== "me" && !message.system && !message.call && !message.deleted);
    const cursor = chat.deviceReadThrough;
    const sequenced = cursor === undefined ? undefined
      : incoming.find((message) => message.sequence !== undefined && message.sequence > cursor);
    let first = sequenced ?? (chat.unread > 0 && incoming.length
      ? incoming.at(-Math.min(chat.unread, incoming.length)) : undefined);
    if (remoteChats?.page && chat.hasOlder && (cursor === undefined ? chat.unread > 0 : (chat.messages[0]?.sequence ?? 0) > cursor)) {
      const match = await remoteChats.page(chat.id, { ...(cursor === undefined ? { unreadFromDevice: true } : { unreadAfter: cursor }), limit: 1 }).catch(() => undefined);
      if (openingChat.current !== chat.id) return;
      if (match) first = match[0];
    }
    if (!first && !synced) { openingChat.current = undefined; return; }
    const last = incoming.at(-1);
    const count = chat.unread || (cursor === undefined ? 0 : incoming.filter((row) => (row.sequence ?? 0) > cursor).length);
    setUnread(first && last ? { chatId: chat.id, first: first.id, through: { id: last.id, sequence: last.sequence }, count } : undefined);
    if (chat.unread) {
      chat.unread = 0;
      if (!window.location.pathname.startsWith("/dev/preview/")) saveDemo();
    }
  }
  useLayoutEffect(() => {
    openingChat.current = undefined;
    if (!selected) return;
    if (!remoteChats || selected.request) void captureUnread(selected);
  }, [chatId, remoteChats]);
  const lastChatId = useRef(chatId);
  useEffect(() => {
    if (lastChatId.current === chatId) return;
    if (lastChatId.current && state.viewer?.once) {
      const { messageId } = state.viewer;
      forgetChatMedia(lastChatId.current, messageId);
      void remoteChats?.messageAction?.(lastChatId.current, { kind: "close_media", message: messageId }).catch(() => {});
    }
    state.viewer = null;
    state.reply = null;
    state.checked = null;
    state.textSelection = null;
    state.messageDialog = null;
    state.pinnedIndex = 0;
    lastChatId.current = chatId;
  }, [chatId, remoteChats]);

  // Rough last seen under the name: one-to-one chats with someone met in person only
  // (docs/specs/last-seen.md); never groups, communities or requests.
  const headerLastSeen = selected?.request?.scan ? t("chats.justMet") : selected && !isGroup(selected) && !isRequestChat(selected) && !selected.community && selected.personIds.length === 1
    ? lastSeenLine(personById(selected.personIds[0])) : null;
  const [localPins, setLocalPins] = useState<{ chatId: string; messages: Message[] }>();
  const pinChanges = !selected?.messages.length || !remoteChats?.page ? undefined
    : selected.messages.filter(m => m.pinnedAt).map(m => m.id + "/" + m.pinnedAt).join();
  const [pinRevision, setPinRevision] = useState(0);
  useEffect(() => {
    if (!chatId || !remoteChats?.page || pinChanges === undefined) return;
    let active = true;
    void remoteChats.page(chatId, { pinned: true, limit: 40 }).then(messages => {
      if (active) setLocalPins({ chatId, messages });
    }).catch(() => {});
    return () => { active = false; };
  }, [chatId, remoteChats, pinChanges, pinRevision, selected?.listSequence]);
  // Demo pin mutations are local; a new array, append, or pin action invalidates this lookup.
  const pins = useMemo(() => (remoteChats?.page && !selected?.request
    ? localPins?.chatId === chatId ? localPins?.messages ?? [] : []
    : selected?.messages.filter(m => m.pinnedAt) ?? []).slice().sort((a, b) => b.pinnedAt! - a.pinnedAt!),
    [remoteChats, selected?.messages, selected?.messages.length, localPins, chatId, pinRevision]);
  const pin = pins[state.pinnedIndex % pins.length];
  const groupChat = !!selected && isGroup(selected);
  const authorColors = selected && groupChat ? senderColorSlots([
    ...selected.personIds,
    ...timeline.rows.filter(message => !message.system && !message.call).map(message => message.authorId),
  ].filter(id => id !== "me")) : undefined;
  // Messages cleared for everyone (or expired) on another device: their decrypted media goes too.
  useEffect(() => { if (selected && !selected.hasOlder) pruneChatMedia(selected); }, [chatId, selected?.messages, selected?.messages.length, selected?.hasOlder]);
  // Media sync (docs/specs/media-sync.md): refills your other devices sent for items whose server
  // copy was gone, on opening a chat and every 30 s while some are still awaited.
  useEffect(() => {
    if (!chatId) return;
    void applyMediaRefills();
    const timer = setInterval(() => { if (waitingForRefills()) void applyMediaRefills(); }, 30_000);
    return () => clearInterval(timer);
  }, [chatId]);
  const keepNoteShown = !!selected && mediaSync.native === false && !keepNote.dismissed && timeline.rows.some((message) => showsAvailability(message));
  const checked = state.checked?.map(message => timeline.rows.find(row => row.id === message.id) ?? message) ?? [];
  /** "Sent" goes under the newest own message the server has. */
  const sentForRecoveryPrompt = remoteChats ? selected?.messages.filter((message) =>
    message.authorId === "me" && !message.system && !message.call && !message.deleted && !isUnsent(message)
  ).length ?? 0 : 0;
  const lastOwnSent = [...timeline.rows].reverse().find((m) => m.authorId === "me" && !m.system && !m.call
    && (!m.upload || m.upload.phase === "sent"))?.id;
  const [quotedRows, setQuotedRows] = useState<{ chatId: string; messages: Message[] }>();
  const missingQuotes = remoteChats?.page ? [...new Set(timeline.rows.flatMap(row =>
    row.replyTo && !timeline.rows.some(target => target.id === row.replyTo) ? [row.replyTo] : []))] : [];
  const quoteKey = JSON.stringify(missingQuotes);
  useEffect(() => {
    if (!chatId || !remoteChats?.page || !missingQuotes.length) return;
    let active = true;
    const load = remoteChats.page;
    void Promise.all(missingQuotes.map(around => load(chatId, { around, limit: 1 }))).then(pages => {
      if (active) setQuotedRows({ chatId, messages: pages.flat() });
    }).catch(() => {});
    return () => { active = false; };
  }, [chatId, quoteKey, remoteChats]);
  function replyTarget(id: string) {
    return timeline.rows.find(row => row.id === id)
      ?? (remoteChats?.page && quotedRows?.chatId === chatId ? quotedRows?.messages : selected?.messages)?.find(row => row.id === id);
  }
  const quoted = state.reply && (timeline.rows.find(({ id }) => id === state.reply?.id) ?? state.reply);

  // Voice messages and read-aloud keep playing when this chat closes; the mini-player shows them
  // outside it and brings you back to the message (Marco, 15 Dec 2026).
  useEffect(() => (selected ? showingVoiceChat(selected.id) : undefined), [selected?.id]);
  const voicePlace = useVoicePlace();
  const voiceJump = voicePlace.jump?.chatId === selected?.id ? voicePlace.jump?.messageId : undefined;
  useEffect(() => {
    if (!voiceJump) return;
    // After the chat has opened at its newest messages.
    const timer = window.setTimeout(() => { jump(voiceJump); voiceJumpDone(); }, 160);
    return () => clearTimeout(timer);
  }, [voiceJump]);
  function jump(message: string) {
    void timeline.reveal(presentation.byMessage.get(message)?.id ?? message).catch((error) => notify(friendlyError(error, t("chats.messageUpdateError"))));
  }
  function releasePendingURLs(message: Pick<Message, "media">) {
    for (const item of message.media ?? []) {
      for (const url of new Set(Object.values(item.local ?? {}))) if (url) URL.revokeObjectURL(url);
    }
  }

  function removePending(chat: Conversation, message: Message) {
    releasePendingURLs(message);
    chat.messages = chat.messages.filter(({ id }) => id !== message.id);
  }

  async function deletePending(chat: Conversation, message: Message) {
    const current = chat.messages.find(({ id }) => id === message.id);
    if (!current) return;
    const job = sendingMedia.get(message.id);
    job?.controller.abort();
    sendingMedia.delete(message.id);
    sendingText.get(message.id)?.controller.abort();
    sendingText.delete(message.id);
    if (current.upload?.phase === "preparing" || (!remoteChats && isUnsent(current))) {
      removePending(chat, current);
      return;
    }
    // Keep an acknowledged message on the normal delete path if it won the send race.
    const cancelled = isUnsent(current) && (await remoteChats?.cancelSend?.(chat.id, message.id, job?.items ?? [], job?.submitted ?? false) ?? true);
    if (cancelled) removePending(chat, current);
    else await runMessageAction(chat, { kind: "hide", messages: [message.id] });
  }

  const reactionWrites = useRef(new Map<string, Promise<void>>()).current;
  async function runMessageAction(chat: Conversation, action: MessageAction) {
    if (!remoteChats?.messageAction) {
      applyFixtureMessageAction(chat, action);
      if (action.kind === "pin") setPinRevision(value => value + 1);
      saveDemo();
      return;
    }
    if (action.kind !== "react") {
      await remoteChats.messageAction(chat.id, action);
      if (action.kind === "pin") setPinRevision(value => value + 1);
      await timeline.refresh();
      return;
    }

    // Display unconfirmed intentions over confirmed history so an incoming refresh cannot undo a tap.
    const token = Symbol();
    state.reactions = [...state.reactions, { token, chatId: chat.id, action }];
    const earlier = reactionWrites.get(chat.id);
    const write = (earlier?.catch(() => {}) ?? Promise.resolve())
      .then(() => remoteChats.messageAction!(chat.id, action));
    reactionWrites.set(chat.id, write);
    try {
      await write;
      await timeline.refresh();
    } finally {
      if (reactionWrites.get(chat.id) === write) reactionWrites.delete(chat.id);
      state.reactions = state.reactions.filter((entry) => entry.token !== token);
    }
  }

  function withPendingReactions(chatId: string, message: Message): Message {
    if (message.deleted) return message;
    const pending = state.reactions.filter(({ chatId: id, action }) => id === chatId && action.message === message.id);
    if (!pending.length) return message;
    const reactions = pending.reduce((list, { action }) => applyReaction(list, action.emoji, action.active), message.reactions);
    return { ...message, reactions };
  }

  function messageAction(action: MessageAction) {
    if (selected) void runMessageAction(selected, action).catch((error) => notify(friendlyError(error, t("chats.messageUpdateError"))));
  }
  const exitTextSelection = useCallback(() => { state.textSelection = null; }, [state]);
  function toggleSelected(message: Message) {
    const list = state.checked ?? [];
    state.checked = list.some(row => row.id === message.id) ? list.filter(row => row.id !== message.id) : [...list, message];
  }
  async function copyMessages(messages: Message[]) {
    const copyable = messages.filter((message) => message.text && !message.expiry && !message.deleted);
    if (!copyable.length) return;
    try {
      await navigator.clipboard.writeText(copyable.map(({ text }) => text).join("\n"));
      notify(t("common.copied"));
      state.checked = null;
    } catch { notify(t("chats.copyError")); }
  }
  /** Someone's profile (the regular profile page): from a group message's name or photo, or group info. */
  /** A space or event named in a message (docs/specs/chat-mentions.md). */
  function openMention(mention: MessageMention) {
    if (panel || inShell) openPanel({ kind: mention.kind, id: mention.id });
    else void goto(sectionHref(mention.kind === "space" ? "spaces" : "events", { query: { panel: `${mention.kind}:${mention.id}` } }));
  }
  /** A shared post opens full screen; a shared event, space or project opens its page (docs/specs/chat-shared-items.md). */
  function openShared(item: SharedItem) {
    if (item.kind !== "post") {
      openMention({ kind: item.kind, id: item.id, name: item.name ?? "" });
      return;
    }
    if (panel || inShell) openPanel({ kind: "post", id: item.id });
    else void goto(sectionHref("posts", { query: { panel: `post:${item.id}` } }));
  }
  function openPersonProfile(id: string) {
    if (panel || inShell) openPanel({ kind: "profile", id });
    else void goto(sectionHref("people", { query: { person: id, panel: `profile:${id}` } }));
  }
  function openMedia(message: Message, index: number, gallery?: Message[]) {
    const chat = selected;
    if (!chat) return;
    const show = () => {
      if (lastChatId.current === chat.id) state.viewer = { messageId: message.id, index, gallery, once: message.expiry?.policy.kind === "once" };
    };
    if (message.expiry?.status === "unopened") {
      void runMessageAction(chat, { kind: "open_media", message: message.id }).then(show, (error) => notify(friendlyError(error, t("chats.mediaUnavailable"))));
    } else if (!message.expiry || message.expiry.status === "opened") show();
  }
  function closeMedia() {
    const viewer = state.viewer;
    state.viewer = null;
    if (!viewer?.once || !selected) return;
    forgetChatMedia(selected.id, viewer.messageId);
    const message = selected.messages.find(({ id }) => id === viewer.messageId);
    if (message?.expiry) {
      message.expiry.status = "expired";
      message.media = undefined;
      message.text = "";
    }
    messageAction({ kind: "close_media", message: viewer.messageId });
  }
  useEffect(() => {
    if (!remoteChats) return;
    let busy = false;
    let active = true;
    const refresh = async () => {
      if (busy || document.visibilityState === "hidden") return;
      busy = true;
      try {
        // A request chat (lib/request-chats.ts) is not on the server until it is accepted.
        if (chatId && !chatId.startsWith(REQUEST_CHAT_PREFIX)) {
          const local = await remoteChats.readLocal?.(chatId);
          if (!active) return;
          const cached = local && demo.conversations.find(chat => chat.id === chatId);
          if (cached && (cached.unread || cached.deviceReadThrough !== undefined)) await captureUnread(cached, false);
          if (!active) return;
          await remoteChats.read(chatId);
          // Open and on screen: read up to the newest message (a read receipt only while read
          // receipts are on for everyone in the chat; docs/specs/chat-receipts.md).
          const shown = demo.conversations.find((c) => c.id === chatId);
          if (!active || !shown) return;
          await captureUnread(shown);
          if (!active) return;
          const through = Math.max(0, ...shown.messages.map((m) => m.sequence ?? 0));
          if (document.visibilityState === "visible") void closeChatNotifications(chatId);
          if (through && document.visibilityState === "visible") await remoteChats.markRead?.(chatId, through).catch(() => {});
        } else await remoteChats.refresh();
        // An accepted request hands over once its real chat has arrived.
        syncRequestChats();
      } catch (error) {
        if (active) reportRefreshError(error);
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
    void timeline.refresh().catch(() => {});
  }, [selected?.listSequence, selected?.messages]);
  useEffect(() => {
    if (!timeline.older && !timeline.newer) return;
    const expiries = timeline.rows.flatMap(row => row.expiresAt ? [Date.parse(row.expiresAt)] : []);
    if (!expiries.length) return;
    const delay = Math.min(2147483647, Math.max(0, Math.min(...expiries) - Date.now() + 1));
    const timer = setTimeout(() => { void timeline.refresh().catch(() => {}); }, delay);
    return () => clearTimeout(timer);
  }, [timeline.rows]);
  useEffect(() => {
    if (!chatId || replyFocus !== chatId) return;
    replyFocus = "";
    document.querySelector<HTMLTextAreaElement>(".conversation textarea[data-composer-input]")?.focus();
  }, [chatId, panel]);
  const targetMessage = page.url.searchParams.get("message");
  const openedTarget = useRef("");
  useEffect(() => {
    if (!chatId || !targetMessage) { openedTarget.current = ""; return; }
    const key = chatId + "/" + targetMessage;
    if (openedTarget.current === key) return;
    let active = true;
    void timeline.reveal(targetMessage).then(found => {
      if (active && found) openedTarget.current = key;
    }).catch(() => {});
    return () => { active = false; };
  }, [chatId, targetMessage, selected?.messages, selected?.listSequence]);
  useEffect(() => {
    if (panel || !page.url.searchParams.get("new")) return;
    state.chooserOpen = true;
    const url = new URL(page.url.href);
    url.searchParams.delete("new");
    void goto(url.pathname + url.search + url.hash, { replace: true, reset: false, shallow: true });
  }, [page.url.href]);

  // Without an unread divider opening a chat shows the newest message; a new message keeps you there when
  // you were already there or sent it. Reading older messages is never interrupted by a jump
  // (a sync that adds or replaces messages while you scroll back).
  const stick = useRef({ id: "", count: 0, last: "", fromBottom: 0, atBottom: true, anchor: undefined as ReturnType<typeof readingPosition> });
  useLayoutEffect(() => {
    const list = refs.messagesElement;
    if (!list) return;
    const measure = () => {
      stick.current.fromBottom = list.scrollHeight - list.scrollTop;
      setShowLatest(stick.current.fromBottom - list.clientHeight > 24 || timeline.newer);
    };
    measure();
    let previousTop = list.scrollTop;
    const heights = new Map<Element, number>();
    const observer = new ResizeObserver(entries => {
      let resized = false;
      for (const entry of entries) {
        const height = entry.contentRect.height;
        if (heights.has(entry.target) && heights.get(entry.target) !== height) resized = true;
        heights.set(entry.target, height);
      }
      // A PDF preview or transcript can expand above the reader after a local page arrives.
      if (resized && list.scrollTop === previousTop) {
        const anchor = stick.current.anchor;
        if (stick.current.atBottom && !timeline.newer) list.scrollTop = list.scrollHeight;
        else if (anchor) {
          const row = list.querySelector<HTMLElement>(`[data-message-id="${CSS.escape(anchor.id)}"]`);
          if (row) list.scrollTop += row.getBoundingClientRect().top - list.getBoundingClientRect().top - anchor.offset;
        }
      }
      measure();
    });
    observer.observe(list);
    for (const row of list.querySelectorAll("[data-message-id]")) observer.observe(row);
    const onScroll = () => {
      const delta = list.scrollTop - previousTop;
      previousTop = list.scrollTop;
      measure();
      stick.current.atBottom = !timeline.newer && stick.current.fromBottom - list.clientHeight <= 2;
      stick.current.anchor = readingPosition(list);
      if (panel && chatId) chatScrolls.set(chatId, {
        top: list.scrollTop, atBottom: stick.current.atBottom, anchor: stick.current.anchor,
      });
      const threshold = Math.min(360, list.clientHeight * 0.6);
      if (delta < 0 && timeline.older && list.scrollTop < threshold) {
        void timeline.advance("older").catch(error => notify(friendlyError(error, t("chats.messageUpdateError"))));
      } else if (delta > 0 && timeline.newer && stick.current.fromBottom - list.clientHeight < threshold) {
        void timeline.advance("newer").catch(error => notify(friendlyError(error, t("chats.messageUpdateError"))));
      }
    };
    list.addEventListener("scroll", onScroll, { passive: true });
    return () => {
      observer.disconnect();
      list.removeEventListener("scroll", onScroll);
    };
  }, [chatId, panel, timeline.rows[0]?.id, timeline.rows.at(-1)?.id, timeline.newer, timeline.older, state.chatInfo]);
  // Scroll events alone miss a reader already at the top (wheel, scrollbar, a failed page):
  // the loading row asks for the next page for as long as it is on screen.
  const [olderRow, setOlderRow] = useState<HTMLButtonElement | null>(null);
  useEffect(() => {
    if (!olderRow || !refs.messagesElement) return;
    const seen = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) void timeline.advance("older").catch(error => notify(friendlyError(error, t("chats.messageUpdateError"))));
    }, { root: refs.messagesElement });
    const frame = requestAnimationFrame(() => seen.observe(olderRow));
    return () => { cancelAnimationFrame(frame); seen.disconnect(); };
  }, [olderRow, timeline.rows[0]?.id, timeline.rows.at(-1)?.id]);
  const positionedUnread = useRef<typeof unread>(undefined);
  const requestedUnread = useRef<typeof unread>(undefined);
  const resumedChat = useRef<string | undefined>(undefined);
  const shownRows = useRef("");
  useLayoutEffect(() => {
    const list = refs.messagesElement;
    if (!list || !selected || state.chatInfo) return;
    const { id, messages } = selected;
    const opened = stick.current.id !== id;
    const last = messages.at(-1);
    const changedTail = !!last && last.id !== stick.current.last;
    const grew = messages.length > stick.current.count;
    // The loaded rows were replaced (journal read, page swap) while the reader sits at the bottom.
    const rowsKey = `${id}:${timeline.rows[0]?.id}:${timeline.rows.at(-1)?.id}`;
    const rowsMoved = !opened && rowsKey !== shownRows.current;
    shownRows.current = rowsKey;
    stick.current = { ...stick.current, id, count: messages.length, last: last?.id ?? "" };
    if (opened) { stick.current.atBottom = true; stick.current.anchor = undefined; }
    const saved = opened && panel && history.state?.tabPaneOwner ? chatScrolls.get(id) : undefined;
    if (opened) resumedChat.current = saved ? id : undefined;
    if (saved) {
      if (!saved.atBottom && saved.anchor) void timeline.reveal(saved.anchor.id, saved.anchor.offset).catch(() => {});
      else list.scrollTop = saved.atBottom ? list.scrollHeight : saved.top;
      positionedUnread.current = unread;
      return;
    }
    // The live read cursor can arrive after the pane has restored the reading position.
    if (!targetMessage && resumedChat.current !== id && firstUnread && positionedUnread.current !== unread) {
      const divider = list.querySelector<HTMLElement>(".chat-unread-divider");
      if (divider) {
        list.scrollTop += divider.getBoundingClientRect().top - list.getBoundingClientRect().top - 12;
        positionedUnread.current = unread;
        return;
      }
      if (requestedUnread.current !== unread) {
        requestedUnread.current = unread;
        // The unread row is not in the loaded rows: reveal it, and when it cannot be found
        // (nothing mounted, nothing returned) fall back to the newest message, never the top.
        void timeline.reveal(firstUnread, 12).then((found) => {
          if (found) return;
          positionedUnread.current = unread;
          timeline.latest();
        }, () => { positionedUnread.current = unread; timeline.latest(); });
        return;
      }
      if (!list.querySelector(".chat-unread-divider") && messages.length && !timeline.older) {
        positionedUnread.current = unread;
        list.scrollTop = list.scrollHeight;
      }
      return;
    }
    if (playingMessage || targetMessage) return;
    if (changedTail && !opened && last?.authorId === "me" && last.upload) timeline.latest();
    else if (changedTail && grew && !opened && last?.authorId === "me" && !stick.current.atBottom) {
      // Sending while reading older messages (or on an older page) shows the new message.
      timeline.latest();
      list.scrollTop = list.scrollHeight;
      stick.current.atBottom = true;
    } else if (!timeline.newer && (opened || ((grew || changedTail || rowsMoved) && stick.current.atBottom))) list.scrollTop = list.scrollHeight;
    else if (!opened && (grew || changedTail) && stick.current.anchor) {
      const { id, offset } = stick.current.anchor;
      void timeline.reveal(id, offset).catch(() => {});
    }
  }, [chatId, panel, selected?.messages.length, selected?.messages.at(-1)?.id, firstUnread,
    timeline.rows[0]?.id, timeline.rows.at(-1)?.id, state.chatInfo]);

  useLayoutEffect(() => {
    if (!playingMessage || state.chatInfo) return;
    const list = refs.messagesElement;
    const row = list?.querySelector<HTMLElement>(`[data-message-id="${CSS.escape(playingMessage)}"]`);
    if (!list) return;
    if (!row) { void timeline.reveal(playingMessage, 12).catch(() => {}); return; }
    const frame = list.getBoundingClientRect();
    const target = row.getBoundingClientRect();
    if (target.top < frame.top || target.bottom > frame.bottom) {
      list.scrollTo({ top: list.scrollTop + target.top - frame.top - 12, behavior: reducedMotion() ? "instant" : "smooth" });
    }
  }, [playingMessage, state.chatInfo]);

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
        {!panel && <aside
          aria-label={t("chats.a11yConversations")}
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
              {withBreaks(t("chats.listHeading"))}
            </h1>
          </div>
          <FilterPanel section="chats" count={conversations.length} active={filtering > 0} activeCount={filtering} onReset={clearFilters}>
            {REFINED ? <FilterRow icon="message-circle" title={t("people.filterShow")}>
              <ChoicePills single label={t("chats.a11yShowChatsWith")} selected={[chatFilter.who]} onChange={([who]) => (chatFilter.who = who as ChatWho)}
                choices={CHAT_WHO.map(({ id, labelKey }) => ({ id, label: t(labelKey), icon: WHO_ICONS[id] }))} />
              <ChoicePills label={t("people.filterTitle")} selected={[...(chatFilter.unread ? ["unread"] : []), ...(chatFilter.unanswered ? ["unanswered"] : [])]}
                onChange={(on) => { chatFilter.unread = on.includes("unread"); chatFilter.unanswered = on.includes("unanswered"); }}
                choices={[{ id: "unread", label: t("chats.filterUnread"), icon: "mail" }, { id: "unanswered", label: t("chats.filterUnanswered"), icon: "reply" }]} />
            </FilterRow> : <>
            <div role="tablist" aria-label={t("chats.a11yShowChatsWith")} className="sc-chatspage tabs chat-who">
              {CHAT_WHO.map(({ id, labelKey }) => (
                <button key={id} role="tab" aria-selected={chatFilter.who === id} onClick={() => (chatFilter.who = id)} className="sc-chatspage">
                  {t(labelKey)}
                </button>
              ))}
            </div>
            <div className={["sc-chatspage", "filter-row"].join(" ")}>
              <span className="sc-chatspage">
                {t("chats.conversationCount", { count: listEntries.length })}
              </span>
              <span className="sc-chatspage filter-toggles">
              <button
                aria-pressed={chatFilter.unread}
                onClick={() => (chatFilter.unread = !chatFilter.unread)}
                className={["sc-chatspage", chatFilter.unread ? "active" : ""].filter(Boolean).join(" ")}
              >
                <Icon name={"chatFilter"}></Icon>
                {t("chats.filterUnreadOnly")}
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
                {t("chats.filterUnanswered")}
              </button>
              </span>
            </div>
            </>}
          </FilterPanel>
          {filtering ? (
            <p role="status" className="sc-chatspage filtered-hint">
              <span>{t("chats.filteredHint", { filters: chatFilterLabel(chatFilter) })}</span>
              <span aria-hidden="true"> · </span>
              <button type="button" className="sc-chatspage" onClick={clearFilters}>{t("chats.clearFilter")}</button>
            </p>
          ) : null}
          {waitingCommunities.map(community => <CommunityChatRow key={community.id} title={community.title} unread={0}
            onOpen={() => { state.communityId = community.id; }}>{null}</CommunityChatRow>)}
          {state.showArchived ? (
            <div className="sc-chatspage archived-header">
              <button type="button" className="sc-chatspage archived-back" onClick={() => (state.showArchived = false)}>
                ‹ {t("common.chats")}
              </button>
              <h2 className="sc-chatspage">{t("chats.archivedChats")}</h2>
            </div>
          ) : archivedCount ? (
            <button type="button" className="sc-chatspage archived-entry" onClick={() => (state.showArchived = true)}>
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" strokeLinecap="round">
                <path d="M3 4h18v4H3zM5 8v12h14V8M10 12h4" />
              </svg>
              <span>{t("chats.archivedChats")}</span>
              <span className="sc-chatspage archived-count">{archivedCount}</span>
            </button>
          ) : null}
          {askBanner && !state.showArchived ? <NotificationAskBanner onTurnOn={bannerTurnOn} onClose={closeAskBanner} /> : null}
          {historyPrompt.due && backend().history && !state.showArchived ? (
            <HistoryBanner onChoose={() => { state.historySetup = true; historySetupDone(); }} onClose={historySetupDone} />
          ) : null}
          {state.historySetup && backend().history ? <HistorySetup history={backend().history!} onClose={() => { state.historySetup = false; }} /> : null}
          {!state.showArchived ? <PhotoQuestionCard /> : null}
          {pinned.length ? <section className="chat-section pinned-chats"><div className="sc-chatspage chat-items">{pinned.map(listRow)}</div></section> : null}
          {!state.showArchived ? <CatchUpCard onOpenChat={select} skip={yourTurn} /> : null}
          {listLoading ? <ChatListSkeleton /> : null}
          {yourTurn.length ? <section className="chat-section your-turn">
            <SectionHeader icon="reply" level={2}>{t("chats.yourTurn")}</SectionHeader>
            <div className="sc-chatspage chat-items">{yourTurn.map(listRow)}</div>
          </section> : null}
          {REFINED && recent.length && !state.showArchived ? <SectionHeader icon="message-circle" level={2}>{t("shell.thisWeek")}</SectionHeader> : null}
          <div
            className={["sc-chatspage", "chat-items"].filter(Boolean).join(" ")}
          >
            {recent.map(listRow)}
          </div>
          {earlier.length ? (
            <>
              {REFINED ? <SectionHeader icon="history" level={2}>{t("shell.earlier")}</SectionHeader> : <h2
                className={["sc-chatspage", "older-heading"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {withBreaks(t("chats.olderHeading"))}
              </h2>}
              <div
                className={["sc-chatspage", "chat-items"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {earlier.map(listRow)}
              </div>
            </>
          ) : null}
          {!conversations.length && !listLoading ? (
            <>
              <div
                className={["sc-chatspage", "empty"].filter(Boolean).join(" ")}
              >
                <h3 className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {(chatFilter.unread || chatFilter.unanswered) && chatFilter.who === "all"
                    ? t("chats.emptyCaughtUp")
                    : t("chats.emptyNoMatch")}
                </h3>
                <p className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {chatFilter.unanswered && chatFilter.who === "all"
                    ? t("chats.emptyUnansweredBody")
                    : chatFilter.unread && chatFilter.who === "all"
                    ? t("chats.emptyUnreadBody")
                    : filtering ? t("chats.emptyFilteredBody") : t("chats.emptySearchBody")}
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
            <Modal aria-label={t("chats.deleteTitle", { name: dialogChat.title })} onClose={() => (state.dialog = null)} className="sc-chatspage modal chat-action-dialog">
              <h2 className="sc-chatspage">{t("chats.deleteTitle", { name: dialogChat.title })}</h2>
              <p className="sc-chatspage">{remoteChats
                ? t("chats.deleteBodyAccount")
                : t("chats.deleteBodyDevice")}</p>
              <div className="sc-chatspage dialog-actions">
                <button type="button" className="sc-chatspage button outline" onClick={() => (state.dialog = null)}>
                  {t("common.cancel")}
                </button>
                <button
                  type="button"
                  className="sc-chatspage button danger"
                  onClick={() => {
                    const id = dialogChat.id;
                    state.dialog = null;
                    if (remoteChats?.remove) {
                      void remoteChats.remove(id).then(() => notify(t("chats.deleted")), () => notify(t("chats.deleteError")));
                      return;
                    }
                    demo.conversations = demo.conversations.filter((chat) => chat.id !== id);
                    saveDemo();
                    notify(t("chats.deleted"));
                  }}
                >
                  {t("common.delete")}
                </button>
              </div>
            </Modal>
          ) : null}
          {dialogChat && state.dialog?.kind === "mute" ? (
            <Modal aria-label={t("chats.muteTitle", { name: dialogChat.title })} onClose={() => (state.dialog = null)} className="sc-chatspage modal chat-action-dialog">
              <h2 className="sc-chatspage">{t("chats.muteTitle", { name: dialogChat.title })}</h2>
              <div className="sc-chatspage choice-list">
                {MUTE_CHOICES.map((choice) => (
                  <button
                    key={choice.id}
                    type="button"
                    className="sc-chatspage choice"
                    onClick={() => {
                      state.dialog = null;
                      saveMute(dialogChat, muteUntil(choice.id, new Date()), t(choice.doneKey));
                    }}
                  >
                    {t(choice.labelKey)}
                  </button>
                ))}
              </div>
              <button type="button" className="sc-chatspage button outline" onClick={() => (state.dialog = null)}>
                {t("common.cancel")}
              </button>
            </Modal>
          ) : null}
          {dialogChat && state.dialog?.kind === "remind" ? (
            <Modal aria-label={t("chats.remindTitle", { name: dialogChat.title })} onClose={() => (state.dialog = null)} className="sc-chatspage modal chat-action-dialog">
              <h2 className="sc-chatspage">{t("chats.remindTitle", { name: dialogChat.title })}</h2>
              {dialogChat.reminder ? <p className="sc-chatspage">{t("chats.reminderSetFor", { when: reminderLabel(dialogChat.reminder, now) })}</p> : null}
              <div className="sc-chatspage choice-list">
                {REMIND_CHOICES.map((choice) => (
                  <button key={choice.id} type="button" className="sc-chatspage choice" onClick={() => setReminder(dialogChat, remindAt(choice.id, new Date()))}>
                    {t(choice.labelKey)}
                  </button>
                ))}
              </div>
              <form
                className="sc-chatspage custom-reminder"
                onSubmit={(event) => {
                  event.preventDefault();
                  const at = new Date(state.customReminder);
                  if (!state.customReminder || Number.isNaN(at.getTime()) || at <= new Date()) {
                    notify(t("chats.reminderPast"));
                    return;
                  }
                  setReminder(dialogChat, at);
                }}
              >
                <label className="sc-chatspage">
                  {t("chats.reminderCustom")}
                  <input type="datetime-local" value={state.customReminder} min={toLocalInput(new Date())} onChange={(event) => (state.customReminder = event.currentTarget.value)} />
                </label>
                <button type="submit" className="sc-chatspage button primary">
                  {t("chats.reminderSetButton")}
                </button>
              </form>
              <div className="sc-chatspage dialog-actions">
                {dialogChat.reminder ? (
                  <button type="button" className="sc-chatspage button outline" onClick={() => setReminder(dialogChat, null)}>
                    {t("chats.reminderCancel")}
                  </button>
                ) : null}
                <button type="button" className="sc-chatspage button outline" onClick={() => (state.dialog = null)}>
                  {t("common.close")}
                </button>
              </div>
            </Modal>
          ) : null}
        </aside>}
        <section
          aria-label={
            selected
              ? t("chats.a11yConversationWith", { name: selected.title })
              : t("chats.chooseConversation")
          }
          className={["sc-chatspage", "conversation"].filter(Boolean).join(" ")}
        >
          {selected && state.chatInfo ? (
            <ChatInfo key={selected.id} olderPage={remoteChats?.page && selected.hasOlder ? before => remoteChats.page!(selected!.id, { before, limit: 40 }) : undefined}
              chat={selected}
              live={!!remoteChats && !selected.request}
              canBlock={!isGroup(selected)}
              blocked={!isGroup(selected) && isBlocked(selected.personIds[0])}
              onBack={() => (state.chatInfo = false)}
              onOpenProfile={() => {
                if (isGroup(selected!)) {
                  state.chatInfo = false;
                  state.groupInfo = true;
                  return;
                }
                const id = selected!.personIds[0];
                if (panel || inShell) openPanel({ kind: "profile", id });
                else void goto(sectionHref("people", { query: { person: id, panel: `profile:${id}` } }));
              }}
              onOpenMedia={openMedia}
              onClear={() => (state.messageDialog = { kind: "clear", messages: [] })}
              onReadReceipts={remoteChats?.setReadReceipts ? async (on) => {
                const scope = isGroup(selected!) ? "group" : "chat";
                try {
                  await remoteChats.setReadReceipts!(scope, selected!.id, on);
                } catch (error) {
                  notify(friendlyError(error, t("chats.readReceiptsError")));
                }
              } : undefined}
              onBlock={async () => {
                const person = personById(selected!.personIds[0]);
                try {
                  await blockFromChat(person);
                  saveDemo();
                  notify(t("chats.blocked", { name: person.name.split(" ")[0] }));
                } catch (error) {
                  notify(friendlyError(error, t("chats.blockError")));
                }
              }}
              onUnblock={async () => {
                const person = personById(selected!.personIds[0]);
                try {
                  await unblockPerson(person.id);
                  notify(t("chats.unblocked", { name: person.name.split(" ")[0] }));
                } catch (error) {
                  notify(friendlyError(error, t("chats.unblockError")));
                }
              }}
              onDisappearing={() => (state.disappearingPicker = true)}
            />
          ) : selected ? (
            <>
              <header
                className={["sc-chatspage", "chat-header"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <button
                  aria-label={!historyLabel || historyLabel === t("common.chats") ? t("chats.a11yBackToChats") : t("chats.a11yBackTo", { name: historyLabel })}
                  onClick={() => select("")}
                  className={["sc-chatspage", "back-chat"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <PaneClose />
                  {REFINED ? <Lucide name="chevron-left" size={24} stroke={2.4} className="back-chevron" /> : <Icon name={"back"}></Icon>}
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
                  aria-label={isGroup(selected) ? t("groups.a11yInfoFor", { name: selected.title }) : headerLastSeen ? selected.title : undefined}
                  aria-describedby={headerLastSeen ? `chat-last-seen-${selected.id}` : undefined}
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
                  {headerLastSeen ? (
                    <span className="sc-chatspage partner-text">
                      <strong className="sc-chatspage">{selected.title}</strong>
                      <small id={`chat-last-seen-${selected.id}`} className="sc-chatspage chat-last-seen" data-testid="chat-last-seen">{headerLastSeen}</small>
                    </span>
                  ) : <strong className="sc-chatspage">{selected.title}</strong>}
                </a>
                {/* Top right (owner, 5 Dec 2026, like Telegram): "…" opens the chat info page,
                    then the one call button, rightmost (tap: voice, hold: video). */}
                {REFINED || isRequestChat(selected) ? null : (
                  <button type="button" className="sc-chatspage chat-call chat-more" aria-label={t("chats.a11yChatInfo")} title={t("chats.a11yChatInfo")}
                    data-testid="chat-info-open" onClick={() => (state.chatInfo = true)}>
                    <CallIcon name="more" size={22} />
                  </button>
                )}
                {/* Group chats call the whole group (mesh, up to 6; docs/specs/calls.md "Group calls"). */}
                {!isRequestChat(selected) && (isGroup(selected) ? !selected.group?.pending : !isBlocked(selected.personIds[0])) ? (
                  calls.minimized && callInChat(selected.id) ? (
                    <CallHeaderControl call={calls.current!} />
                  ) : isGroup(selected) && joinableCall(selected.id) ? (
                    <JoinCallButton call={joinableCall(selected.id)!} title={selected.title}
                      onJoin={(media) => void joinCall(selected!.id, media)} />
                  ) : (
                    <ChatCallButton name={selected.title}
                      disabled={!!calls.current && calls.current.phase !== "ended"}
                      lockedReason={isGroup(selected) ? undefined : callLockedReason(selected)}
                      onCall={(media) => void startCall(selected!.id, media)} />
                  )
                ) : null}
                {REFINED && !isRequestChat(selected) ? <RoundButton icon="ellipsis" label={t("chats.a11yChatInfo")} iconSize={20} stroke={2.6}
                  className="chat-more" data-testid="chat-info-open" onClick={() => (state.chatInfo = true)} /> : null}
              </header>
              {state.checked && <div className="chat-message-toolbar" aria-label={t("chats.a11yMessageSelection")}>
                <button type="button" className="button outline" onClick={() => (state.checked = null)}>{t("common.cancel")}</button>
                <strong>{t("chats.selectedCount", { count: checked.length })}</strong>
                <button type="button" className="button outline" disabled={!checked.length || checked.some((message) => isUnsent(message) || message.expiry || message.deleted)} onClick={() => (state.messageDialog = { kind: "forward", messages: checked })}>{t("chats.forward")}</button>
                <button type="button" className="button outline" disabled={!checked.some((message) => message.text && !message.expiry && !message.deleted)} onClick={() => void copyMessages(checked)}>{t("common.copy")}</button>
                <button type="button" className="button outline" disabled={!checked.length} onClick={() => (state.messageDialog = { kind: "delete", messages: checked })}>{t("common.delete")}</button>
              </div>}
              {pin && <button type="button" className="chat-pinned-message" aria-label={t("chats.a11yJumpToPinned")}
                aria-describedby={pinDescriptionId} onClick={() => {
                state.pinnedIndex = (state.pinnedIndex + 1) % pins.length;
                jump(pins[state.pinnedIndex].id);
              }}>
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                  <path d="M9 4h6l-1 6 4 3v2H6v-2l4-3-1-6Z M12 15v5" />
                </svg>
                <span><strong>{t("chats.pinnedMessage")}</strong><small id={pinDescriptionId}>{pin.text || t("chats.media")}</small></span>
                {pins.length > 1 && <span className="chat-pin-position">{state.pinnedIndex % pins.length + 1}/{pins.length}</span>}
              </button>}
              {selected.community?.moderation?.tier === "cloud_review" && <div className="community-review-banner">
                <CommunityReviewNotice policy={selected.community.moderation} />
                <button type="button" className="button outline" onClick={() => { state.communityId = selected.community!.id; }}>
                  {t("groups.communityReviewManage")}
                </button>
              </div>}
              {connectivity.offline && <OfflineBanner text={offlineChatNotice(chatReadAt.get(selected.id))} />}
              <div className="chat-log">
              <div
                id={"chat-messages"}
                aria-live={"polite"}
                aria-relevant={"additions"}
                role={"log"}
                aria-label={t("chats.a11yMessages")}
                className={["sc-chatspage", "messages"]
                  .filter(Boolean)
                  .join(" ")}
                ref={setMessageList}
              >
                {timeline.older ? <button type="button" className="older-row" data-testid="older-messages" ref={setOlderRow}
                  onClick={() => void timeline.advance("older").catch(error => notify(friendlyError(error, t("chats.messageUpdateError"))))}>
                  <i aria-hidden="true" />{t("chats.loadingOlder")}
                </button> : null}
                {!timeline.older && <>
                {!isGroup(selected) && selected.personIds[0] ? <ChatStart name={selected.title} avatar={chatAvatar(selected)}
                  profileHref={sectionHref("people", { query: { person: selected.personIds[0], panel: `profile:${selected.personIds[0]}` } })}
                  onProfile={panel ? event => { event.preventDefault(); openPanel({ kind: "profile", id: selected!.personIds[0] }); } : undefined}
                  meeting={meetingPlace}
                  metOpening={metOpening}
                  onEditMeeting={() => (state.metSheet = true)}
                  encryption={remoteChats && selected.community?.moderation?.tier !== "cloud_review" ? { postQuantum: selected.postQuantum, hint: !selected.postQuantum && !selected.request ? UPGRADE_HINT : undefined } : null}
                  demoNote={remoteChats ? undefined : t("chats.demoNote")}
                  settings={selected.request ? undefined : { disappearing: selected.disappearing, muted: isMuted(selected, now), onOpen: () => (state.chatInfo = true) }} />
                : selected.community?.moderation?.tier !== "cloud_review" && <p
                  className={["sc-chatspage", "device-note"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {remoteChats ? (
                    <span data-encryption={selected.postQuantum ? "post-quantum" : "classical"}>
                      {encryptionSentence("chat", selected.postQuantum)}
                      {!selected.postQuantum && !selected.request ? <small className="encryption-hint">{UPGRADE_HINT}</small> : null}
                    </span>
                  ) : t("chats.demoNote")}
                </p>}
                {/* A chat that started through a profile link (docs/specs/profile-links.md). */}
                {!isGroup(selected) && selected.link && selected.personIds[0] && !demo.people.some((person) => person.id === selected.personIds[0] && person.connected) ? (() => {
                  const peer = selected.personIds[0];
                  const incoming = incomingMetRequest(peer);
                  if (incoming && backend().connectionCodes) {
                    const connections = backend().connectionCodes!;
                    return <LinkChatTop side="accept" name={selected.title}
                      onMet={() => connections.accept(incoming.id)} />;
                  }
                  if (selected.link === "received") return (
                    <LinkChatTop side="owner" name={selected.title} asked={askedToMeet(peer)}
                      onMet={async () => {
                        await backend().profileLinks?.met(peer);
                        await pollSocial();
                        notify(t("chats.metRequestSent", { name: selected.title.split(" ")[0] }));
                      }} />
                  );
                  return guestAccount ? <LinkChatTop side="guest" onSignup={() => guestAccount("signup")} /> : null;
                })() : null}
                {isGroup(selected) && isGroupAdmin(selected) ? (
                  <GroupChatTop members={selected.personIds.length + 1} max={groupMax(selected.group)} requests={selected.group?.joinRequests ?? []}
                    onInvite={() => { state.groupInvite = true; }}
                    onAccept={async (request) => { await groups().approveJoin(selected!.id, request); notify(t("groups.joinAccepted")); }}
                    onDecline={async (request) => { await groups().declineJoin(selected!.id, request); notify(t("groups.joinDeclined")); }} />
                ) : null}
                {selected.group?.pending ? (
                  <p role="status" className="sc-chatspage device-note group-pending">
                    {t("groups.devicePending")}
                  </p>
                ) : selected.enrolling ? (
                  <p role="status" className="sc-chatspage device-note group-pending">
                    {t("chats.enrolling", { name: selected.title })}
                  </p>
                ) : null}
                {!selected.request && isGroup(selected) ? (
                  canChangeDisappearing(selected) ? (
                    <button type="button" className="sc-chatspage disappearing-top" data-testid="disappearing-top"
                      data-on={selected.disappearing ? "" : undefined} onClick={() => (state.disappearingPicker = true)}>
                      {disappearingTopLine(selected.disappearing)} <span className="sc-chatspage">{t("chats.disappearingTapToChange")}</span>
                    </button>
                  ) : (
                    <p className="sc-chatspage disappearing-top" data-testid="disappearing-top" data-on={selected.disappearing ? "" : undefined}>
                      {disappearingTopLine(selected.disappearing)} {disappearingAdminsOnly()}
                    </p>
                  )
                ) : null}
                </>}
                <SharedSummaries.Provider value={presentation.summaries}>
                {selected.messages.length ? (
                  presentation.entries.map((entry, entryIndex) => {
                    const day = REFINED ? entryDay(entry, now.getTime()) : undefined;
                    const newDay = day && day !== (entryIndex ? entryDay(presentation.entries[entryIndex - 1], now.getTime()) : undefined)
                      ? <p className="chat-day" key={`day-${day}`}>{day}</p> : null;
                    if (entry.kind === "call") {
                      const card = <CallCard card={entry.card} chatId={selected.id} otherName={groupChat ? undefined : selected.title} otherAvatar={groupChat ? undefined : chatAvatar(selected)} />;
                      const anchor = entry.card.transcript;
                      // Only Summarize in a call card's menu, and only with a transcript to summarise.
                      return anchor ? (
                        <ChatMessageActions key={entry.card.id} message={anchor} summaryOnly summaryPart={summaryKey(selected.id, entry.card.id, "call")}
                          summaryShown={!!entry.card.summary} onSelect={() => {}} onSelectText={() => {}} onExitTextSelection={() => {}}
                          onReply={() => {}} onCopy={() => {}} onPin={() => {}} onReact={() => {}} onDialog={() => {}}>{newDay}{card}</ChatMessageActions>
                      ) : <Fragment key={entry.card.id}>{newDay}{card}</Fragment>;
                    }
                    const message = withPendingReactions(selected.id, entry.message);
                    const hasAuthor = groupChat && message.authorId !== "me";
                    const person = hasAuthor ? personById(message.authorId) : undefined;
                    const author = person?.id === message.authorId ? person : undefined;
                    return message.call ? (
                    <Fragment key={message.id}>{newDay}<CallLine message={message} by={author?.name} /></Fragment>
                  ) : message.system ? (
                    <Fragment key={message.id}>{newDay}<p className="sc-chatspage system-line" data-message-id={message.id} data-system={message.system.type}>
                      {systemText(message.system, message.authorId)}
                      <time className="sc-chatspage" dateTime={message.sentAt}>{messageTime(message)}</time>
                    </p></Fragment>
                  ) : (
                    <Fragment key={message.id}>
                    {newDay}
                    {firstUnread === message.id && unread && <>
                      <div className="chat-unread-divider">{unread.count > 0
                        ? t("chats.unreadMessages", { count: unread.count }) : t("chats.actionUnread")}</div>
                      {!selected.request && unreadSpoken !== unread && <SpeakNewMessages onSpeak={() => {
                        setUnreadSpoken(unread);
                        speak(selected, message, unread.through);
                      }} />}
                    </>}
                    <ChatMessageActions message={message} playing={playingMessage === message.id} checked={state.checked ? state.checked.some(row => row.id === message.id) : undefined}
                      selectingText={state.textSelection === message.id}
                      summaryPart={messageSummaryPart(selected.id, message)}
                      summaryShown={!!message.media?.some((item) => item.summary?.length)}
                      onSelectText={() => { state.textSelection = message.id; }}
                      onExitTextSelection={exitTextSelection}
                      onSelect={() => toggleSelected(message)}
                      onReply={() => { state.reply = message; refs.messagesElement?.parentElement?.querySelector<HTMLTextAreaElement>("textarea[data-composer-input]")?.focus(); }}
                      onCopy={() => void copyMessages([message])}
                      onSpeak={!selected.request && canSpeakMessage(message) ? () => speak(selected, message) : undefined}
                      onReport={!selected.request && backend().posts?.report ? () => { state.reporting = { chatId: selected.id, message }; } : undefined}
                      onPin={() => messageAction({ kind: "pin", message: message.id, pinned: !message.pinnedAt })}
                      onReact={(emoji) => messageAction({ kind: "react", message: message.id, emoji, active: !message.reactions?.some((reaction) => reaction.emoji === emoji && reaction.mine) })}
                      onDialog={(kind, emoji) => (state.messageDialog = { kind, messages: [message], emoji })}>
                      <MessageBubble
                        chatId={selected.id}
                        coverImportedSticker={communityMediaProtected(selected, message)}
                        message={message}
                        selectingText={state.textSelection === message.id}
                        animateSend={animatedSends.has(message.id) ? () => animatedSends.delete(message.id) : undefined}
                        own={message.authorId === "me"}
                        request={!!selected.request}
                        quote={message.pictureReply ? (
                          <PictureQuote reply={message.pictureReply}
                            label={pictureReplyLabel(message.pictureReply, personById(message.pictureReply.owner).name.split(" ")[0], message.authorId === "me", message.pictureReply.owner === "me")} />
                        ) : message.replyTo && <Quote message={replyTarget(message.replyTo)} onClick={() => jump(message.replyTo!)} />}
                        media={message.expiry && message.expiry.status !== "opened" && !message.upload ? (
                          <MediaExpiryTile message={message} onOpen={() => openMedia(message, 0)} />
                        ) : message.media?.length ? (
                          <>
                            <ChatMediaGrid chat={selected} message={message} playInline={!state.viewer}
                              onOpen={(index) => openMedia(message, index)}
                              onRetry={message.upload?.phase === "failed" ? () => void upload(message.id) : undefined} />
                            <ChatFiles chat={selected} message={message} selectingText={state.textSelection === message.id}
                              onOpen={(index) => openMedia(message, index)}
                              onRetry={message.upload?.phase === "failed" ? () => void upload(message.id) : undefined} />
                          </>
                        ) : undefined}
                        authorName={hasAuthor ? author?.handle || author?.name || t("chats.someone") : undefined}
                        authorAvatar={author?.avatar}
                        authorColor={authorColors?.get(message.authorId)}
                        onAuthor={author ? () => openPersonProfile(message.authorId) : undefined}
                        onMention={openMention}
                        onShared={openShared}
                      ></MessageBubble>
                      {remoteChats && message.authorId === "me" ? (() => {
                        // Media show their own progress and retry in the grid.
                        const phase = message.upload?.phase;
                        if (phase === "failed" && !message.media?.length) {
                          return <MessageStatus state="failed" reason={message.upload?.error} onRetry={() => void deliver(message.id)} />;
                        }
                        if (phase === "sending" && !message.media?.length) return <MessageStatus state="sending" />;
                        if ((!phase || phase === "sent") && message.id === lastOwnSent) {
                          return <MessageStatus state="sent" label={phase ? t("chats.statusSent") : receiptLabel(selected, message)} />;
                        }
                        return null;
                      })() : null}
                      {message.attachment && remoteChats ? (
                        <button className="button outline" onClick={() => {
                          void remoteChats.download(selected.id, message.id, message.attachment!)
                            .catch((error: Error) => notify(friendlyError(error)));
                        }}>{t("chats.download", { file: message.attachment })}</button>
                      ) : null}
                      {message.expiry?.status === "opened" && message.expiry.policy.kind === "timed" &&
                        <MediaExpiryTile message={message} onExpire={() => {
                          forgetChatMedia(selected.id, message.id);
                          if (state.viewer?.messageId === message.id) state.viewer = null;
                          if (remoteChats) void remoteChats.read(selected.id).catch(() => {});
                          else { message.expiry!.status = "expired"; message.media = undefined; message.text = ""; saveDemo(); }
                        }} />}
                    </ChatMessageActions>
                    </Fragment>
                  ); })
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
                        {t("chats.welcomeTitle")}
                      </h2>
                      <p className={["sc-chatspage"].filter(Boolean).join(" ")}>
                        {isGroup(selected) ? t("chats.welcomeGroup", { name: selected.title }) : t("chats.welcomeChat", { name: selected.title })}
                      </p>
                    </div>
                  </>
                )}
                </SharedSummaries.Provider>
              </div>
              {timeline.loading && <small className="chat-page-progress" role="status">{t("common.loading")}</small>}
              {showLatest && <button type="button" className="chat-jump-latest" aria-label={t("chats.a11yJumpToLatest")}
                aria-controls="chat-messages" onClick={() => {
                  timeline.latest();
                }}>
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                  <path d="m6 9 6 6 6-6" />
                </svg>
              </button>}
              </div>
              <Fragment key={selected.id}>
                {pictureReplyDrafts[selected.id] && !selected.request?.state?.startsWith("pending") ? (
                  <div className="chat-reply-draft" data-testid="picture-reply-draft">
                    <PictureQuote reply={pictureReplyDrafts[selected.id]} label={draftLabel(pictureReplyDrafts[selected.id])}
                      onDismiss={() => clearPictureReplyDraft(selected!.id)} />
                  </div>
                ) : null}
                {quoted && <div className="chat-reply-draft"><Quote message={quoted} reply onClick={() => jump(quoted.id)} />
                  <button type="button" className="button outline" aria-label={t("chats.a11yDismissReply")} onClick={() => (state.reply = null)}>×</button></div>}
                {keepNoteShown && !state.checked ? <MediaKeepNote onDismiss={dismissKeepNote} /> : null}
                {!state.checked && !selected.request && !keepNoteShown && <ProtectAccountHost messageCount={sentForRecoveryPrompt} />}
                {state.checked ? null : selected.request ? (
                  <RequestComposer chat={selected} draft={draft} />
                ) : !isGroup(selected) && isBlocked(selected.personIds[0]) ? (
                  <div className="sc-chatspage chat-blocked" role="status" data-testid="chat-blocked">
                    <span>{t("chats.blockedBanner", { name: selected.title.trim().split(/\s+/)[0] })}</span>
                    <button type="button" className="button outline" onClick={() => {
                      const person = personById(selected!.personIds[0]);
                      void unblockPerson(person.id).then(() => notify(t("chats.unblocked", { name: person.name.split(" ")[0] })),
                        (error) => notify(friendlyError(error, t("chats.unblockError"))));
                    }}>{t("chats.unblock")}</button>
                  </div>
                ) : <>
                  {/* Community chats: before your first message, say who sees what (docs/specs/lockdown.md LD-10). */}
                  {selected.community && !selected.messages.some((message) => message.authorId === "me" && !message.system) ?
                    <p className="community-public-notice" role="note" data-testid="community-public-notice">{t("privacy.communityPublicNotice")}</p> : null}
                  <MessageComposer key={selected.id} draft={draft} mentions
                  schedules={remoteChats ? backend().messageSchedules?.(selected.id) : demoSchedules(selected.id)}
                  scheduleReplyTo={state.reply?.id} onScheduled={() => { state.reply = null; }}
                  onSend={(text, preview, mentions) =>
                  remoteChats ? sendRemote(text, undefined, preview, mentions) : send(text, undefined, preview, mentions)}
                  onSharePlace={({ text, place, shared }) => remoteChats
                    ? sendRemote(text, undefined, undefined, undefined, undefined, place, shared)
                    : send(text, undefined, undefined, undefined, place, shared)}
                  onSendFile={sendFiles} onSendVoice={sendVoice} voiceChat={{ id: selected.id, title: selected.title }}
                  recipient={isGroup(selected) ? selected.title : selected.title.trim().split(/\s+/)[0]}
                  mediaSettings={{ canExpire: !remoteChats || !!remoteChats.messageAction }}
                  prepareMedia={(file, progress) => prepareChatMedia([file], progress).then(([item]) => item)}
                  onLockedAttachment={signupForFiles}
                  attachLockedReason={REAL_BACKEND && !(backend().canAttachFiles?.() ?? true) ? t("chats.attachLockedGuest") : undefined}
                  // i18n-ignore: the message text of a demo sticker is content (what previews show), like a sent message
                  onSticker={(sticker) => (remoteChats?.sendSticker ? void sendSticker(sticker) : send(`Sticker: ${sticker.alt}`, sticker))}></MessageComposer></>}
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
                  {t("chats.chooseConversation")}
                </h2>
                <button
                  onClick={() => (state.chooserOpen = true)}
                  className={["sc-chatspage", "button primary"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {t("chats.startConversation")}
                </button>
                <small className={["sc-chatspage"].filter(Boolean).join(" ")}>
                  {remoteChats ? t("chats.chooseConnection") : t("chats.demoSaved")}
                </small>
              </div>
            </>
          )}
        </section>
      </div>
      {state.chooserOpen ? (
        <BottomSheet
          aria-labelledby={"new-chat-title"}
          onClose={() => { state.chooserOpen = false; state.directChooser = false; }}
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
              {t("chats.chooserTitle")}
            </h2>
            <button
              aria-label={t("chats.a11yCloseChooser")}
              onClick={() => { state.chooserOpen = false; state.directChooser = false; }}
              className={["sc-chatspage", "close"].filter(Boolean).join(" ")}
            >
              {"×"}
            </button>
          </div>
          {backend().communities && !state.directChooser && <button type="button" className="sc-chatspage new-group-entry"
            onClick={() => {
              state.directChooser = true;
              document.querySelector<HTMLInputElement>("dialog .people-search input")?.focus();
            }}>
            <span className="sc-chatspage new-group-icon" aria-hidden="true"><ActionIcon name="chat" size={22} /></span>
            <strong>{t("groups.communityNewChat")}</strong>
          </button>}
          {!state.directChooser && <>
          {canStartGroups() ? (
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
                <strong className="sc-chatspage">{t("groups.newGroup")}</strong>
                <small className="sc-chatspage">{t("groups.newGroupHint")}</small>
              </span>
            </button>
          ) : (
            <p className="sc-chatspage new-group-locked">{t("groups.newGroupLocked")}</p>
          )}
          {backend().communities && canCreateGroups() && <button type="button" className="sc-chatspage new-group-entry"
            onClick={() => {
              state.chooserOpen = false;
              state.newCommunity = true;
              void backend().spaces?.refresh().catch(() => {});
            }}>
            <span className="sc-chatspage new-group-icon" aria-hidden="true"><Icon name="people" width={22} height={22} /></span>
            <strong>{t("groups.newCommunity")}</strong>
          </button>}
          </>}
          <label
            className={["sc-chatspage", "people-search"]
              .filter(Boolean)
              .join(" ")}
          >
            {t("chats.searchPeople")}
            <input
              placeholder={t("chats.searchPlaceholder")}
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
                  {t("chats.noPeopleMatch")}
                </p>
              </>
            )}
          </div>
        </BottomSheet>
      ) : null}
      {state.newCommunity && backend().communities && <CommunityCreateSheet
        spaces={demo.spaces.filter(space => space.live === true)}
        onCreate={(draft, photo) => backend().communities!.create(draft, photo)}
        onCreated={({ id }) => {
          state.newCommunity = false;
          state.communityId = id;
        }}
        onClose={() => (state.newCommunity = false)} />}
      {state.communityId && backend().communities && <CommunityDetailSheet key={state.communityId} id={state.communityId}
        channels={demo.conversations.filter(chat => chat.community?.id === state.communityId)}
        onChannel={id => { state.communityId = null; select(id); }}
        onJoined={() => setCommunityRefresh(revision => revision + 1)}
        onClose={() => {
          state.communityId = null;
          const url = new URL(location.href);
          if (url.searchParams.has("community")) {
            url.searchParams.delete("community");
            history.replaceState(history.state, "", url);
          }
        }} />}
      {state.newGroup ? (
        <NewGroupDialog
          max={startGroupMax()}
          limited={!!planLimits.value.free}
          photos={canCreateGroups()}
          people={groupCandidates("")}
          recent={recentGroupCandidates()}
          onCreate={(name, ids, photo) => groups().create(name, ids, photo)}
          onCreated={(id) => {
            state.newGroup = false;
            select(id);
          }}
          onClose={() => (state.newGroup = false)}
        />
      ) : null}
      {selected && state.viewer ? (
        <ChatMediaViewer chat={remoteChats?.page ? { ...selected, messages: state.viewer.gallery ?? timeline.rows } : selected} messageId={state.viewer.messageId} index={state.viewer.index} onClose={closeMedia} />
      ) : null}
      {state.reporting && <ReportDialog kind="message" encrypted onClose={() => (state.reporting = null)}
        onSend={async (reason, note) => {
          const { chatId, message } = state.reporting!;
          await backend().posts!.report!({ kind: "message", id: message.id, reason, note, text: message.text, chatId });
          notify(t("requests.reported"));
        }} />}
      {selected && state.messageDialog && <ChatMessageDialog
        kind={state.messageDialog.kind}
        messages={state.messageDialog.messages.map((message) => timeline.rows.find(({ id }) => id === message.id) ?? message)}
        emoji={state.messageDialog.emoji}
        destinations={demo.conversations.filter((chat) => !chat.group?.pending)}
        onClose={() => (state.messageDialog = null)}
        onConfirm={async (value) => {
          const chat = selected;
          const dialog = state.messageDialog;
          if (!dialog) return;
          const messages = dialog.messages;
          switch (dialog.kind) {
            case "reaction":
              await runMessageAction(chat, { kind: "react", message: messages[0].id, emoji: String(value), active: false });
              break;
            case "edit":
              await runMessageAction(chat, { kind: "edit", message: messages[0].id, text: String(value) });
              break;
            case "delete":
              if (value === "everyone") {
                for (const message of messages) await runMessageAction(chat, { kind: "delete", message: message.id });
              } else {
                for (const message of messages.filter(isUnsent)) await deletePending(chat, message);
                const sent = messages.filter((message) => !isUnsent(message));
                if (sent.length) await runMessageAction(chat, { kind: "hide", messages: sent.map(({ id }) => id) });
              }
              break;
            case "clear": {
              // From the chat info page: back to the (now empty) chat.
              state.chatInfo = false;
              // For everyone, on all their devices (docs/specs/chat-clear.md).
              const cleared = chat.messages.map(({ id }) => id);
              if (remoteChats?.clear) await remoteChats.clear(chat.id);
              else {
                const now = new Date();
                chat.messages = [{
                  id: crypto.randomUUID(), authorId: "me", sequence: now.getTime(), text: "", sentAt: now.toISOString(),
                  time: formatTime(now, { hour: "2-digit", minute: "2-digit" }),
                  system: { type: "cleared", through: Math.max(0, ...chat.messages.map(({ sequence }) => sequence ?? 0)) },
                }];
                saveDemo();
              }
              for (const id of cleared) forgetChatMedia(chat.id, id);
              break;
            }
            case "forward":
              for (const id of value as string[]) {
                const destination = demo.conversations.find((entry) => entry.id === id);
                if (!destination) continue;
                for (const message of messages) {
                  if (remoteChats?.forwardMessage) await remoteChats.forwardMessage(chat.id, message.id, id);
                  else {
                    appendFixtureMessage(destination, message.text, message.sticker, undefined, undefined, message.linkPreview, message.mentions);
                    Object.assign(destination.messages.at(-1)!, { media: message.media, forwarded: true });
                    saveDemo();
                  }
                }
              }
              break;
          }
          state.checked = null;
          state.messageDialog = null;
        }}
      />}
      {selected && state.metSheet && personById(selected.personIds[0]) ? (
        <MetSheet name={personById(selected.personIds[0]).name.split(" ")[0]} value={meetingPlace}
          onSave={(place) => saveMetPlace({ person: personById(selected!.personIds[0]) }, place)} onClose={() => (state.metSheet = false)} />
      ) : null}
      {selected && state.disappearingPicker ? (
        <DisappearingPicker seconds={selected.disappearing ?? 0} canChange={canChangeDisappearing(selected)}
          onClose={() => (state.disappearingPicker = false)}
          onChoose={async (seconds) => {
            const chat = selected!;
            if (!remoteChats) {
              setDemoDisappearing(chat, seconds);
              saveDemo();
              return;
            }
            try {
              await backend().setDisappearing!(chat.id, seconds);
            } catch (error) {
              notify(friendlyError(error, t("chats.disappearingError")));
              throw error;
            }
          }} />
      ) : null}
      {speechUnavailable && <ReadAloudApp onClose={() => setSpeechUnavailable(false)} />}
      {selected && state.groupInvite && isGroup(selected) ? (
        <GroupInvite groupName={selected.title} people={groupCandidates("", selected.personIds)} onAdd={(ids) => groups().add(selected!.id, ids)} members={selected.personIds.length + 1} onNotice={notify}
          onClose={() => { state.groupInvite = false; }}
          actions={{
            load: () => groups().inviteLink(selected!.id),
            create: (options) => groups().createInviteLink(selected!.id, options),
            update: (options) => groups().updateInviteLink(selected!.id, options),
            revoke: () => groups().revokeInviteLink(selected!.id),
          }} />
      ) : null}
      {selected && state.groupInfo && isGroup(selected) ? (
        <GroupInfo
          chat={selected}
          person={(id) => personById(id)}
          candidates={groupCandidates("", selected.personIds)}
          muted={isMuted(selected, now)}
          onMute={(choice) => {
            saveMute(selected!, choice ? muteUntil(choice, new Date()) : null,
              !choice ? t("chats.notificationsOn") : t(MUTE_CHOICES.find((c) => c.id === choice)!.doneKey));
          }}
          onAdd={(ids) => groups().add(selected!.id, ids)}
          onRemove={(id) => groups().remove(selected!.id, id)}
          onSetAdmin={(id, admin) => groups().setAdmin(selected!.id, id, admin)}
          onRename={(name) => groups().rename(selected!.id, name)}
          onSetPhoto={(photo) => groups().setPhoto(selected!.id, photo)}
          inviteLink={{
            load: () => groups().inviteLink(selected!.id),
            create: (options) => groups().createInviteLink(selected!.id, options),
            update: (options) => groups().updateInviteLink(selected!.id, options),
            revoke: () => groups().revokeInviteLink(selected!.id),
          }}
          onNotice={notify}
          onLeave={async () => {
            const title = selected!.title;
            await groups().leave(selected!.id);
            state.groupInfo = false;
            select("");
            notify(t("groups.left", { name: title }));
          }}
          onOpenProfile={(id) => {
            state.groupInfo = false;
            openPersonProfile(id);
          }}
          onClose={() => (state.groupInfo = false)}
        />
      ) : null}
    </>
  );
}
