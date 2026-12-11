import { t } from "#lib/i18n";
/**
 * On the author's own public post: where it was cross-posted through Buffer and how that went
 * (sent, queued with its time, waiting for the post to be published, failed with the reason),
 * with Retry for failures (docs/specs/crossposting.md). Nobody else ever gets these rows.
 * Native: CrosspostStatusView.swift.
 */
import { useState } from "react";
import { useStore } from "#lib/store";
import { isDirect, serviceName, bufferError, crosspostApi, crosspostResults, statusText, type Crosspost, type CrosspostBackend } from "#lib/crosspost";
import { ServiceBadge } from "./BufferSettings";
import "./CrosspostStatus.css";
import type { CrosspostLink } from "#lib/types";

export function CrosspostLinks({ links }: { links: CrosspostLink[] }) {
  const valid = links.filter(({ url }) => /^https?:\/\//i.test(url));
  if (!valid.length) return null;
  return (
    <section className="crosspost-status" aria-label={t("crosspost.alsoPostedOn")}>
      <p className="crosspost-status-head">{t("crosspost.alsoPostedOn")}</p>
      <ul>{valid.map(({ service, url }, index) => (
        <li key={index}><ServiceBadge service={service} />
          <a href={url} target="_blank" rel="noopener noreferrer">{serviceName(service)}</a>
        </li>
      ))}</ul>
    </section>
  );
}

export interface CrosspostStatusProps {
  postId: string;
  rows: Crosspost[];
  api?: CrosspostBackend;
}

export default function CrosspostStatus({ postId, rows: initial, api = crosspostApi() }: CrosspostStatusProps) {
  useStore();
  const rows = crosspostResults[postId] ?? initial;
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState("");
  if (!rows.length) return null;
  const failed = rows.filter((row) => row.status === "failed");

  async function retry(channels: string[]) {
    if (!api) return;
    setBusy(channels.length === 1 ? channels[0] : "all");
    setError("");
    try {
      crosspostResults[postId] = (await api.retry(postId, channels)).crossposts;
    } catch (e) {
      setError(bufferError(e, t("crosspost.retryError")));
    } finally {
      setBusy(null);
    }
  }

  const heading = rows.some((row) => isDirect(row.service)) ? t("crosspost.statusTitleDirect") : t("crosspost.statusTitle");
  return (
    <section className="crosspost-status" aria-label={t(rows.some((row) => isDirect(row.service)) ? "crosspost.a11yStatusDirect" : "crosspost.a11yStatus")} data-component="CrosspostStatus">
      <p className="crosspost-status-head">{heading} <small>{t("crosspost.statusOnlyYouSmall")}</small></p>
      <ul>
        {rows.map((row) => (
          <li key={row.channel_id} data-status={row.status} data-channel={row.channel_id}>
            <ServiceBadge service={row.service} />
            <span className="crosspost-status-text">
              <span className="crosspost-status-label">{row.label}</span>
              <small>{statusText(row)}{row.url ? <> · <a href={row.url} target="_blank" rel="noreferrer noopener">{t("crosspost.open")}</a></> : null}</small>
            </span>
            {row.status === "failed" && api ? (
              <button type="button" className="button outline" disabled={!!busy} aria-label={t("crosspost.a11yRetry", { channel: row.label })}
                onClick={() => void retry([row.channel_id])}>{t(busy === row.channel_id ? "crosspost.retrying" : "crosspost.retry")}</button>
            ) : null}
          </li>
        ))}
      </ul>
      {failed.length > 1 && api ? <button type="button" className="text-button" disabled={!!busy} onClick={() => void retry(failed.map((row) => row.channel_id))}>
        {t(busy === "all" ? "crosspost.retrying" : "crosspost.retryAllFailed")}</button> : null}
      {error ? <p className="crosspost-status-error" role="alert">{error}</p> : null}
    </section>
  );
}
