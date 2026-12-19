import { t } from "#lib/i18n";
import "./TicketBadge.css";

/** "Ticket required": on event cards, event pages, conferences and their sessions. */
export default function TicketBadge() {
  return <span className="ticket-badge" data-component="TicketBadge">{t("events.ticketRequired")}</span>;
}
