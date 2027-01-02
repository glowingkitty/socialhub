/** "This video is too big": whoever has no Plus sends a file over the plan's size. */
import { t } from "#lib/i18n";
import { formatBytes } from "#lib/post-quota";
import { fileLimit, type FileLimitQuestion } from "#lib/file-limit";
import { planLimits } from "#lib/plan-limits";
import { useStore } from "#lib/store";
import LimitSheet from "./LimitSheet";
import { usePlusOffer } from "./usePlusOffer";

export default function FileLimitSheet({ question }: { question: FileLimitQuestion }) {
  useStore();
  const { onPlus, ...offer } = usePlusOffer();
  const { fileBytes = 10 * 1024 ** 2, plusFileBytes = 100 * 1024 ** 2 } = planLimits.value;
  return <LimitSheet title={question.video ? t("chats.limitVideoTitle") : t("chats.limitFileTitle")}
    note={t("chats.limitFileNote", { size: formatBytes(question.size), max: formatBytes(fileBytes) })}
    free={question.smaller ? { icon: "video", title: t("chats.limitSmaller"), note: t("chats.limitSmallerNote", { size: formatBytes(question.smaller) }), onSelect: () => question.answer(true) } : undefined}
    plus={{ icon: "sparkles", title: t("chats.limitFilePlus", { max: formatBytes(plusFileBytes) }), note: t("chats.limitFilePlusNote") }}
    leave={t("chats.limitFileLeave")} {...offer} onPlus={() => { question.answer(false); onPlus(); }} onClose={() => question.answer(false)} />;
}

/** Wherever a file is sent from. */
export function FileLimitHost() {
  useStore();
  return fileLimit.question ? <FileLimitSheet question={fileLimit.question} /> : null;
}
