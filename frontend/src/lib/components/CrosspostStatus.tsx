import { useState } from "react";
import { t } from "#lib/i18n";
import { mediaOff } from "#lib/media";
import { useStore } from "#lib/store";
import { accountLabel, isDirect, serviceName, bufferError, crosspostApi, crosspostResults, statusText, type Crosspost, type CrosspostBackend } from "#lib/crosspost";
import type { CrosspostLink } from "#lib/types";
import { ServiceBadge } from "./BufferSettings";
import "./CrosspostStatus.css";

const logos = import.meta.glob<string>("./crosspost-icons/*.svg", { eager: true, import: "default", query: "?url" });

function PlatformIcon({ service }: { service: string }) {
  const logo = logos[`./crosspost-icons/${service === "twitter" ? "x" : service}.svg`];
  if (!logo || mediaOff) return <ServiceBadge service={service} />;
  return <span aria-hidden="true" className="crosspost-platform-icon" data-service={service}
    style={{ maskImage: `url("${logo}")` }} />;
}

export function postPermalink(raw?: string | null): URL | undefined {
  if (!raw || !/^https?:\/\//i.test(raw)) return;
  try {
    const url = new URL(raw);
    if (url.hostname && !url.username && !url.password) return url;
  } catch {
    return;
  }
}

function OpenPost({ url, destination }: { url: URL; destination: string }) {
  return <button type="button" className="button outline"
    aria-label={t("crosspost.a11yOpen", { destination })}
    onClick={() => window.open(url.href, "_blank", "noopener,noreferrer")}>{t("crosspost.open")}</button>;
}

export function CrosspostLinks({ links }: { links: CrosspostLink[] }) {
  const valid = links.flatMap(({ service, url }) => {
    const permalink = postPermalink(url);
    return permalink ? [{ service, permalink }] : [];
  });
  if (!valid.length) return null;
  return (
    <section className="crosspost-status" aria-label={t("crosspost.alsoPostedOn")}>
      <h3 className="crosspost-status-head">{t("crosspost.alsoPostedOn")}</h3>
      <ul>{valid.map(({ service, permalink }, index) => (
        <li key={index}>
          <PlatformIcon service={service} />
          <span className="crosspost-status-label">{serviceName(service)}</span>
          <OpenPost url={permalink} destination={serviceName(service)} />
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

  const direct = rows.some((row) => isDirect(row.service));
  return (
    <section className="crosspost-status" aria-label={t(direct ? "crosspost.a11yStatusDirect" : "crosspost.a11yStatus")} data-component="CrosspostStatus">
      <header className="crosspost-status-header">
        <h3 className="crosspost-status-head">{t(direct ? "crosspost.statusTitleDirect" : "crosspost.statusTitle")}</h3>
        <small>{t("crosspost.statusOnlyYou")}</small>
      </header>
      <ul>
        {rows.map((row) => {
          const platform = serviceName(row.service);
          const account = accountLabel(row);
          const state = statusText(row);
          const url = row.status === "sent" ? postPermalink(row.url) : undefined;
          return (
            <li key={row.channel_id} data-status={row.status} data-channel={row.channel_id}>
              <PlatformIcon service={row.service} />
              <span className="crosspost-status-text">
                {account && <span className="crosspost-status-label" title={account}>{account}</span>}
                {account ? <small>{platform}</small> : <span className="crosspost-status-label">{platform}</span>}
                {state && <small className="crosspost-delivery-state">{state}</small>}
              </span>
              {url ? <OpenPost url={url} destination={account ? `${platform} · ${account}` : platform} /> : null}
              {row.status === "failed" && api ? (
                <button type="button" className="button outline" disabled={!!busy} aria-label={t("crosspost.a11yRetry", { channel: row.label })}
                  onClick={() => void retry([row.channel_id])}>{t(busy === row.channel_id ? "crosspost.retrying" : "crosspost.retry")}</button>
              ) : null}
            </li>
          );
        })}
      </ul>
      {failed.length > 1 && api ? <button type="button" className="text-button" disabled={!!busy} onClick={() => void retry(failed.map((row) => row.channel_id))}>
        {t(busy === "all" ? "crosspost.retrying" : "crosspost.retryAllFailed")}</button> : null}
      {error ? <p className="crosspost-status-error" role="alert">{error}</p> : null}
    </section>
  );
}
