/**
 * After accepting a connection request (People cards), the "where you met" step opens: the
 * add-contact form, prefilled with the private name and photo the requester sent with the
 * request (docs/specs/invite-links.md). This hands the prefill from People to that page once.
 */
export interface AcceptedContact {
  personId: string;
  name: string;
  /** The requester's private photo as a data URL, if they sent one. */
  photo?: string;
}

let pending: AcceptedContact | null = null;

export function handOverAccepted(contact: AcceptedContact) {
  pending = contact;
}
/** The accepted request to prefill, once. */
export function takeAccepted(): AcceptedContact | null {
  const next = pending;
  pending = null;
  return next;
}
