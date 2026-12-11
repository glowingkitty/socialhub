export type ImportSource = "signal" | "telegram";

export interface SignalContact {
  name: string;
  phones: string[];
  signalLinks: string[];
  lastContact: number | null;
}

export interface TelegramContact {
  name: string;
  phones: string[];
  telegramLinks: string[];
}

export interface AddressBookContact {
  name: string;
  phones: string[];
  addressBook: true;
}

export type ImportContact = SignalContact | TelegramContact | AddressBookContact;
export interface ImportOutcome {
  created: number;
  updated: number;
}

export type Match = "new" | "already-added" | "add-link" | "conflict";

export type ImportResult = {
  contacts: SignalContact[];
  counts: {
    recipients: number;
    ignoredRecipients: number;
    skippedLines: number;
    missingNameOrPhone: number;
    withoutDirectChat: number;
    contacts: number;
  };
} | {
  contacts: (TelegramContact | AddressBookContact)[];
  counts: {
    contacts: number;
    noPhone: number;
    invalidPhone: number;
    missingName: number;
  };
};

export type ImportWorkerMessage =
  | { type: "progress"; read: number; total: number }
  | { type: "complete"; result: ImportResult }
  | { type: "error"; text: string };
