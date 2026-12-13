import { useId, useState } from "react";
import type { CommunityReviewPolicy, CommunityReviewScope, CommunityReviewTier, CommunityReviewUpdate } from "#lib/backend/types";
import { t } from "#lib/i18n";
import "./CommunityReviewSettings.css";

const tiers = [
  ["off", "groups.communityReviewOff"],
  ["on_device_only", "groups.communityReviewLocal"],
  ["cloud_review", "groups.communityReviewCloud"],
] as const;

export function CommunityReviewNotice({ policy }: { policy: Pick<CommunityReviewPolicy, "tier" | "scope"> }) {
  if (policy.tier === "cloud_review") return <p className="community-review-warning" role="status">
    <strong>{t("groups.communityReviewCloud")}. </strong>
    {t("groups.communityReviewCloudWarning")}{" "}
    {t(policy.scope === "images_and_text" ? "groups.communityReviewImagesText" : "groups.communityReviewImages")}.
  </p>;
  if (policy.tier === "off") return <p className="community-review-warning" role="status">{t("groups.communityReviewOffWarning")}</p>;
  return <p>{t("groups.communityReviewLocalHelp")}</p>;
}

interface Props {
  policy: CommunityReviewPolicy;
  busy?: boolean;
  onSave: (update: CommunityReviewUpdate) => void;
}

export default function CommunityReviewSettings({ policy, busy, onSave }: Props) {
  const name = useId();
  const [tier, setTier] = useState<CommunityReviewTier>(policy.tier);
  const [scope, setScope] = useState<CommunityReviewScope>(policy.scope ?? "images");
  const [rules, setRules] = useState(policy.rules);
  const [accept, setAccept] = useState(false);
  const cloud = tier === "cloud_review";
  const activeRules = cloud ? rules.trim() : "";
  const activeScope = cloud ? scope : null;
  const changed = tier !== policy.tier || activeScope !== policy.scope || activeRules !== policy.rules;

  return <form className="community-review-settings" onSubmit={event => {
    event.preventDefault();
    if (changed && (!cloud || (accept && activeRules && policy.cloud_available))) {
      onSave({ tier, scope: activeScope, rules: activeRules, version: policy.version });
    }
  }}>
    <fieldset disabled={busy}>
      <legend>{t("groups.communityReviewTitle")}</legend>
      {tiers.map(([value, label]) => <label key={value}>
        <input type="radio" name={name} checked={value === tier}
          disabled={value === "cloud_review" && !policy.cloud_available && tier !== value}
          onChange={() => { setTier(value); setAccept(false); }} />
        {t(label)}
      </label>)}
      <CommunityReviewNotice policy={{ tier, scope: activeScope }} />
      {cloud && <>
        {!policy.cloud_available && <p role="status">{t("groups.communityReviewUnavailable")}</p>}
        <label>{t("groups.communityReviewRules")}
          <textarea rows={3} maxLength={2000} required value={rules} onChange={event => { setRules(event.target.value); setAccept(false); }} />
        </label>
        <label><input type="radio" name={`${name}-scope`} checked={scope === "images"}
          onChange={() => { setScope("images"); setAccept(false); }} />{t("groups.communityReviewImages")}</label>
        <label><input type="radio" name={`${name}-scope`} checked={scope === "images_and_text"}
          onChange={() => { setScope("images_and_text"); setAccept(false); }} />{t("groups.communityReviewImagesText")}</label>
        <label><input type="checkbox" checked={accept} onChange={event => setAccept(event.target.checked)} />
          {t("groups.communityReviewAccept")}</label>
      </>}
      <button type="submit" className="button outline"
        disabled={!changed || (cloud && (!accept || !activeRules || !policy.cloud_available))}>{t("common.save")}</button>
    </fieldset>
  </form>;
}
