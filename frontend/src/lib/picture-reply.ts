/**
 * Replies to a profile picture (docs/specs/profile-picture-history.md): there are no public
 * comments. The reply button opens the one-to-one chat with the picture's owner exactly the way
 * the profile's Message button does (lib/pages/ProfilePage.tsx `message`), with the picture
 * quoted above the composer. The message carries only a reference (owner and picture id) inside
 * its end-to-end encrypted body. Apple: PictureReply in SocialHubKit ProfilePictures.swift.
 */
import type { PictureReply } from "./backend/types";
import { observable } from "./store";
import { t } from "./i18n";

export interface PictureReplyDraft extends PictureReply {
  /** The owner's first name for "Replying to Ana’s profile picture". */
  name: string;
}

/** Drafts by chat id (this page only: a reply not sent yet is dropped on reload). */
export const pictureReplyDrafts = observable<Record<string, PictureReplyDraft>>({});

export function setPictureReplyDraft(chatId: string, draft: PictureReplyDraft) {
  pictureReplyDrafts[chatId] = draft;
}
export function clearPictureReplyDraft(chatId: string) {
  delete pictureReplyDrafts[chatId];
}
/** "Replying to Ana’s profile picture" (the composer), "Replied to your profile picture" (the owner's copy). */
export function pictureReplyLabel(reply: PictureReply, name: string, ownMessage: boolean, ownerIsMe: boolean): string {
  // The owner's copy names "your" picture; the sender's (and anyone else's) names the owner.
  void reply; void ownMessage;
  return ownerIsMe ? t("pictures.repliedToYours") : t("pictures.repliedTo", { name });
}
/** The picture's possessive name for the composer. */
export const draftLabel = (draft: PictureReplyDraft) => t("pictures.replying", { name: draft.name });
export const unavailablePicture = () => t("pictures.unavailable");
