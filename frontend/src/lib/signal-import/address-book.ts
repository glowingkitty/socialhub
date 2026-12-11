import type { AddressBookContact } from "./types";

/** Read only formatted names and telephone numbers from a UTF-8 vCard 3 or 4 export. */
export function readAddressBook(text: string): AddressBookContact[] {
  const contacts: AddressBookContact[] = [];
  let card: AddressBookContact | undefined;
  for (const line of text.replace(/\r?\n[ \t]/g, "").split(/\r?\n/)) {
    if (/^BEGIN:VCARD$/i.test(line)) {
      card = { addressBook: true, name: "", phones: [] };
    } else if (/^END:VCARD$/i.test(line)) {
      if (card?.name && card.phones.length) contacts.push(card);
      card = undefined;
    } else if (card) {
      const field = /^(?:[\w-]+\.)?(FN|TEL)(?:;[^:]*)?:(.*)$/i.exec(line);
      if (!field) continue;
      const value = field[2].trim();
      if (field[1].toUpperCase() === "FN") {
        card.name = value.replace(/\\([\\,;n])/gi, (_, escaped: string) => escaped.toLowerCase() === "n" ? " " : escaped);
      } else {
        const phone = value.replace(/^tel:/i, "").split(";")[0];
        if (/^\+?[\d ().-]+$/.test(phone) && /\d/.test(phone) && !card.phones.includes(phone)) card.phones.push(phone);
      }
    }
  }
  return contacts;
}
