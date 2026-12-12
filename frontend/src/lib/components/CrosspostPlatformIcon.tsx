import { mediaOff } from "#lib/media";
import { ServiceBadge } from "./BufferSettings";
import "./CrosspostPlatformIcon.css";

const logos = import.meta.glob<string>("./crosspost-icons/*.svg", { eager: true, import: "default", query: "?url" });

export default function CrosspostPlatformIcon({ service }: { service: string }) {
  const logo = logos[`./crosspost-icons/${service === "twitter" ? "x" : service}.svg`];
  if (!logo || mediaOff) return <ServiceBadge service={service} />;
  return <span aria-hidden="true" className="crosspost-platform-icon" data-service={service}
    style={{ maskImage: `url("${logo}")` }} />;
}
