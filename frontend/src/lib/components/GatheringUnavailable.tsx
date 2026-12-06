import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import Icon from "./Icon";
import "./GatheringUnavailable.css";

interface Props {
  kind: "space" | "event";
  backLabel: string;
  onBack: () => void;
}

/**
 * A space or event page opened by id (a chat mention, a link) that this account can't see: a
 * private event, a deleted space. The list is loaded once first, in case it simply wasn't yet
 * (docs/specs/chat-mentions.md).
 */
export default function GatheringUnavailable({ kind, backLabel, onBack }: Props) {
  const [loading, setLoading] = useState(true);
  useEffect(() => {
    let live = true;
    const list = kind === "space" ? backend().spaces : backend().events;
    void (list?.refresh() ?? Promise.resolve()).catch(() => undefined).finally(() => { if (live) setLoading(false); });
    return () => { live = false; };
  }, [kind]);
  const noun = kind === "space" ? "space" : "event";
  return (
    <section className="gathering-unavailable" aria-labelledby="gathering-unavailable-title" data-component="GatheringUnavailable">
      <button type="button" className="gathering-unavailable-back" onClick={onBack} aria-label={`Back to ${backLabel}`} data-component="GatheringUnavailable">
        <Icon name="memberBack" width={14} height={24} />
        {backLabel}
      </button>
      {loading ? (
        <p role="status" data-component="GatheringUnavailable">Loading the {noun}…</p>
      ) : (
        <div className="gathering-unavailable-body" role="status" data-component="GatheringUnavailable">
          <h2 id="gathering-unavailable-title" data-component="GatheringUnavailable">This {noun} isn’t available</h2>
          <p data-component="GatheringUnavailable">
            {kind === "event"
              ? "It may be private, cancelled or deleted, or it isn’t shared with you."
              : "It may have been removed, or it isn’t listed for you."}
          </p>
        </div>
      )}
    </section>
  );
}
