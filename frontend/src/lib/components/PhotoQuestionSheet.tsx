/** The routine photo question in a bottom sheet (opened from the Chats card). Apple: PhotoQuestionSheet in PhotoQuestionView.swift. */
import { t } from "#lib/i18n";
import BottomSheet from "./BottomSheet";
import PhotoQuestion, { type PhotoQuestionProps } from "./PhotoQuestion";

export type PhotoQuestionSheetProps = PhotoQuestionProps & { onClose: () => void };

export default function PhotoQuestionSheet({ onClose, onDone, ...question }: PhotoQuestionSheetProps) {
  return <BottomSheet className="photo-question-sheet" heading={t("notifications.photoQuestionTitle")} onClose={onClose} data-component="PhotoQuestionSheet">
    <PhotoQuestion {...question} onDone={(answer) => { onDone?.(answer); }} />
  </BottomSheet>;
}
