import { useEffect, useId, useState, type FormEvent } from "react";
import BottomSheet from "./BottomSheet";
import CommunityReviewSettings, { CommunityReviewNotice } from "./CommunityReviewSettings";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import type { CommunityRequest, CommunityView } from "#lib/backend/types";
import { notify } from "#lib/demo";
import { canCreateGroups } from "#lib/group-chats";
import { t, useLanguage } from "#lib/i18n";
import { sectionHref } from "#lib/navigation";
import type { Conversation } from "#lib/types";
import Icon from "./Icon";
import "./CommunityCreateSheet.css";

interface Props {
  id: string;
  channels: Conversation[];
  onChannel: (id: string) => void;
  onClose: () => void;
  onJoined?: () => void;
}

export default function CommunityDetailSheet({ id, channels, onChannel, onClose, onJoined }: Props) {
  useLanguage();
  const heading = useId();
  const [detail, setDetail] = useState<CommunityView>();
  const [answers, setAnswers] = useState<Record<number, string>>({});
  const [channelName, setChannelName] = useState("");
  const [requests, setRequests] = useState<CommunityRequest[]>([]);
  const [admission, setAdmission] = useState<CommunityView["join_mode"]>("open");
  const [questionDraft, setQuestionDraft] = useState("");
  const [acceptedCloudVersion, setAcceptedCloudVersion] = useState<number>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const api = backend().communities;

  useEffect(() => {
    if (!api) return;
    let active = true;
    void api.get(id).then(async view => {
      if (!active) return;
      setDetail(view);
      setAdmission(view.join_mode);
      setQuestionDraft(view.questions.join("\n"));
      if (view.admin) {
        const pending = await api.requests(id);
        if (active) setRequests(pending);
      }
    }).catch(() => {
      if (active) setError(t("groups.communityListError"));
    });
    return () => { active = false; };
  }, [api, id]);

  async function change(action: () => Promise<void>) {
    if (busy || !api) return;
    setError("");
    setBusy(true);
    try {
      await action();
      const view = await api.get(id);
      setDetail(view);
      if (view.admin) setRequests(await api.requests(id));
    } catch (failure) {
      setError((failure as Error).message.includes("community_full")
        ? t("groups.communityFull") : friendlyError(failure, t("groups.communityListError")));
    } finally {
      setBusy(false);
    }
  }

  function add(event: FormEvent) {
    event.preventDefault();
    if (api && channelName.trim()) void change(async () => {
      await api.createChannel(id, channelName);
      setChannelName("");
    });
  }

  const member = detail?.membership?.state === "active";
  const pending = detail?.request?.state === "pending";
  const moderation = detail?.moderation;
  const cloud = moderation?.tier === "cloud_review" ? moderation : undefined;
  return (
    <BottomSheet className="community-create-sheet" aria-labelledby={heading} onClose={onClose}>
      <header>
        <h2 id={heading}>{detail?.title ?? channels[0]?.community?.title ?? t("groups.communityTab")}</h2>
        <button type="button" className="utility-circle" aria-label={t("common.close")} onClick={onClose}>
          <Icon name="close" width={18} height={18} />
        </button>
      </header>
      {detail?.description && <p>{detail.description}</p>}
      {moderation && <CommunityReviewNotice policy={moderation} />}
      {error && <p role="alert">{error}</p>}
      {detail?.full && !member && <p>{t("groups.communityFull")}</p>}
      {pending && !member && <p>{t("groups.communityJoinPending")}</p>}
      {api && detail && !member && !pending && !detail.full && canCreateGroups() &&
        <form onSubmit={event => {
          event.preventDefault();
          void change(async () => {
            await api.join(id, detail.questions.map((_, index) => answers[index] ?? ""), cloud?.version);
            onJoined?.();
          });
        }}>
          {detail.join_mode === "approval" && detail.questions.map((question, index) =>
            <label key={index}>{question}<textarea required maxLength={500} value={answers[index] ?? ""}
              onChange={event => {
                const value = event.target.value;
                setAnswers(previous => ({ ...previous, [index]: value }));
              }} /></label>)}
          {cloud && <label><input type="checkbox" checked={acceptedCloudVersion === cloud.version}
            onChange={event => setAcceptedCloudVersion(event.target.checked ? cloud.version : undefined)} />{t("groups.communityReviewAccept")}</label>}
          <button type="submit" className="button primary" disabled={busy || (cloud !== undefined && acceptedCloudVersion !== cloud.version)}>
            {t(detail.join_mode === "open" ? "groups.communityJoin" : "groups.communityRequestJoin")}
          </button>
        </form>}
      {member && api && <>
        {cloud && !cloud.acknowledged && <button type="button" className="button outline" disabled={busy}
          onClick={() => void change(() => api.acknowledgeModeration(id, cloud.version))}>{t("groups.communityReviewAccept")}</button>}
        <ul className="community-detail-channels">
          {channels.map(channel => <li key={channel.id}>
            <button type="button" className="button outline" onClick={() => onChannel(channel.id)}>{channel.title}</button>
          </li>)}
        </ul>
        <button type="button" className="button outline" onClick={() => {
          const link = new URL(sectionHref("chats", { url: location.origin, query: { community: id } }), location.origin).href;
          void navigator.clipboard.writeText(link).then(() => notify(t("groups.communityInviteCopied")), () => setError(t("groups.communityListError")));
        }}>{t("groups.communityInvite")}</button>
        <p><label className="community-membership-setting"><input type="checkbox" checked={!detail.membership?.hidden} disabled={busy}
          onChange={event => { const hidden = !event.target.checked; void change(() => api.setHidden(id, hidden)); }} /> {t("groups.communityMembershipVisible")}</label></p>
        {detail.admin && <>
          {moderation && <CommunityReviewSettings key={moderation.version} policy={moderation} busy={busy}
            onSave={policy => void change(() => api.setModeration(id, policy))} />}
          <form onSubmit={add}>
            <label>{t("groups.communityChannelName")}<input required maxLength={60} value={channelName} onChange={event => setChannelName(event.target.value)} /></label>
            <button type="submit" className="button outline" disabled={busy || !channelName.trim()}>{t("groups.communityAddChannel")}</button>
          </form>
          <form onSubmit={event => {
            event.preventDefault();
            const questions = admission === "open" ? [] : questionDraft.split("\n").map(line => line.trim()).filter(Boolean);
            void change(() => api.settings(id, admission, questions, detail.history_policy));
          }}>
            <fieldset>
              <legend>{t("groups.communityAdmission")}</legend>
              <label><input type="radio" name="community-settings-admission" checked={admission === "open"}
                disabled={busy} onChange={() => setAdmission("open")} />{t("groups.communityOpen")}</label>
              <label><input type="radio" name="community-settings-admission" checked={admission === "approval"}
                disabled={busy} onChange={() => setAdmission("approval")} />{t("groups.communityApproval")}</label>
            </fieldset>
            {admission === "approval" && <label>{t("groups.communityQuestions")}
              <textarea rows={3} maxLength={1004} value={questionDraft} onChange={event => setQuestionDraft(event.target.value)} />
              <small>{t("groups.communityQuestionsHint")}</small>
            </label>}
            <button type="submit" className="button outline" disabled={busy}>{t("common.save")}</button>
          </form>
          <section aria-label={t("groups.communityJoinRequests")}>
            <h3>{t("groups.communityJoinRequests")}</h3>
            {!requests.length && <p>{t("groups.communityNoRequests")}</p>}
            {requests.map(request => <article key={request.id}>
              <strong>{request.account.username}</strong>
              {request.answers.map((answer, index) => <p key={index}>{answer}</p>)}
              <button type="button" className="button outline" disabled={busy} onClick={() => void change(() => api.decide(id, request.id, true))}>{t("groups.accept")}</button>
              <button type="button" className="button outline" disabled={busy} onClick={() => void change(() => api.decide(id, request.id, false))}>{t("groups.decline")}</button>
            </article>)}
          </section>
          <fieldset className="community-history-setting">
            <legend>{t("groups.communityHistory")}</legend>
            {([
              ["full", t("groups.communityHistoryFull")],
              ["from_join", t("groups.communityHistoryFromJoin")],
              ["none", t("groups.communityHistoryNone")],
            ] as const).map(([policy, label]) => <label key={policy}>
              <input type="radio" name="community-history-policy" checked={detail.history_policy === policy} disabled={busy}
                onChange={() => void change(() => api.settings(id, detail.join_mode, detail.questions, policy))} />{label}
            </label>)}
          </fieldset>
          <p>{t("groups.communityHistoryHelp")}</p>
        </>}
      </>}
    </BottomSheet>
  );
}
