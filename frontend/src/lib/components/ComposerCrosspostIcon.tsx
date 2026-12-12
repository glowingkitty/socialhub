import { mediaOff } from "#lib/media";
import { ServiceBadge } from "./BufferSettings";
import "./ComposerCrosspostIcon.css";

const logos = import.meta.glob<string>("./crosspost-icons/*.svg", { eager: true, import: "default", query: "?url" });

export default function ComposerCrosspostIcon({ service }: { service: string }) {
  const logo = logos[`./crosspost-icons/${service === "twitter" ? "x" : service}.svg`];
  if (!logo || mediaOff) return <ServiceBadge service={service} />;
  return <span aria-hidden="true" className="composer-crosspost-icon" data-service={service}
    style={{ maskImage: `url("${logo}")` }} />;
}
