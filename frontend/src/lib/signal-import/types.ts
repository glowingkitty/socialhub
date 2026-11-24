export interface SignalContact {
  name: string;
  phones: string[];
  signalLinks: string[];
  lastContact: number | null;
}

export interface SignalImportResult {
  contacts: SignalContact[];
  counts: {
    recipients: number;
    ignoredRecipients: number;
    skippedLines: number;
    missingNameOrPhone: number;
    withoutDirectChat: number;
    contacts: number;
  };
}

export type SignalWorkerMessage =
  | { type: "progress"; read: number; total: number }
  | { type: "complete"; result: SignalImportResult }
  | { type: "error"; text: string };
