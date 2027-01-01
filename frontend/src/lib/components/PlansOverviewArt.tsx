/**
 * The pictures on the cards of the Guest and Plus overview (board PhOvL / MacOvL): drawn from the
 * app's own icons, generated faces and pictures by type, no media files. Decoration only.
 * Native: PlansOverviewArt.swift.
 */
import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import { typePictureSrc, type PictureType } from "#lib/type-pictures";
import Lucide, { type LucideName } from "./Lucide";

function Face({ id, size }: { id: string; size: number }) {
  return <img className="po-face" src={generatedAvatarSrc(`plans-overview-${id}`)} alt="" width={size} height={size} />;
}
const PEOPLE = ["lena", "ravi", "elif", "noa", "jonas", "mira"];
function Faces({ size, columns }: { size: number; columns: number }) {
  return <span className="po-faces" style={{ gridTemplateColumns: `repeat(${columns}, ${size}px)` }}>
    {PEOPLE.map((id) => <Face key={id} id={id} size={size} />)}
  </span>;
}
function Art({ name, children }: { name: string; children: ReactNode }) {
  return <div className="po-art" data-art={name} aria-hidden="true">{children}</div>;
}
function Round({ name, tone }: { name: LucideName; tone: "call" | "accent" }) {
  return <span className="po-round" data-tone={tone}><Lucide name={name} size={18} /></span>;
}
function Picture({ type }: { type: PictureType }) {
  return <img className="po-picture" src={typePictureSrc(type)} alt="" />;
}

export function SyncArt() {
  return <Art name="sync">
    <span className="po-devices">
      <span className="po-laptop"><span className="po-device"><Faces size={32} columns={3} /></span><span className="po-laptop-foot" /></span>
      <span className="po-device po-tablet"><Faces size={36} columns={2} /></span>
      <span className="po-sync"><Lucide name="refresh-cw" size={26} /></span>
      <span className="po-device po-phone"><Faces size={28} columns={2} /></span>
      <span className="po-device po-watch"><Face id="lena" size={30} /></span>
    </span>
    <span className="po-encrypted"><Lucide name="lock" size={14} />{t("billing.artEncrypted")}</span>
  </Art>;
}
export function ScanArt() {
  return <Art name="scan">
    <span className="po-device po-handset"><Lucide name="qr-code" size={44} /></span>
    <Lucide name="arrow-left-right" size={28} />
    <span className="po-device po-handset"><Face id="lena" size={40} /><small>{t("billing.artName")}</small></span>
  </Art>;
}
export function ChatArt() {
  return <Art name="chat">
    <span className="po-bubble" data-side="them">{t("billing.artHello")}</span>
    <span className="po-bubble" data-side="me">{t("billing.artSoup")}</span>
    <span className="po-row"><Round name="phone" tone="call" /><Round name="video" tone="call" /><Round name="mic" tone="accent" /></span>
  </Art>;
}
export function DeviceArt() {
  return <Art name="device">
    <Lucide name="x" size={22} />
    <span className="po-device po-handset"><Faces size={26} columns={2} /></span>
    <Lucide name="x" size={22} />
  </Art>;
}
export function TogetherArt() {
  return <Art name="together">
    <span className="po-event">
      <Picture type="food" />
      <strong>{t("billing.artEvent")}</strong>
      <span className="po-going">{PEOPLE.slice(0, 4).map((id) => <Face key={id} id={id} size={22} />)}<small>{t("billing.artComing", { count: 12 })}</small></span>
    </span>
  </Art>;
}
export function RequestArt() {
  return <Art name="request">
    <Face id="noa" size={46} />
    <span className="po-bubble" data-side="me">{t("billing.artRequest")}</span>
    <small>{t("billing.artRequestSent")}</small>
  </Art>;
}
export function BackupArt() {
  return <Art name="backup">
    <span className="po-cloud"><Lucide name="cloud" size={84} stroke={1.6} /><Lucide name="lock" size={24} /></span>
    <span className="po-row"><span className="po-switch" /><small>{t("billing.artYouDecide")}</small></span>
  </Art>;
}
const PLACES: LucideName[] = ["globe", "message-square", "image", "clock"];
export function EverywhereArt() {
  return <Art name="everywhere">
    <span className="po-post"><Picture type="crafts" /><i /><i /></span>
    <Lucide name="arrow-right" size={24} />
    <span className="po-places">{PLACES.map((name) => <span key={name} data-place={name}><Lucide name={name} size={20} /></span>)}</span>
  </Art>;
}
