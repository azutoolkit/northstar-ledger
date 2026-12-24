import type { Books } from "@/ledger/books";
import type { Command, Outcome } from "@/ledger/commands";
import type { LedgerError } from "@/ledger/result";

/** The ledger looked at the request and said no. Trying again unchanged gives the same answer. */
export class Refused extends Error {
  override readonly name = "Refused";
  constructor(readonly reason: LedgerError) {
    super(reason.message);
  }
}

/** The request may not have arrived. Sending it again with the same key is safe. */
export class Unreachable extends Error {
  override readonly name = "Unreachable";
  constructor() {
    super("The ledger could not be reached.");
  }
}

export interface Request {
  readonly key: string;
  readonly actorId: string;
  readonly command: Command;
}

interface Asked {
  readonly key: string;
  readonly actorId: string;
}

export interface StatementImported {
  readonly added: number;
  /** Lines the books had already. */
  readonly known: number;
}

/** Work the server does in its own time. Its results arrive with the books. */
export interface WorkClient {
  /** `content` is the file in Base64. */
  addBill(request: Asked & { readonly name: string; readonly content: string }): Promise<void>;
  decideOnDocument(request: Asked & { readonly documentId: string; readonly what: "retry" | "dismiss" }): Promise<void>;
  /** `content` is the text of a CSV file. */
  importStatement(request: Asked & { readonly name: string; readonly content: string }): Promise<StatementImported>;
}

/** Everything the interface needs from whoever keeps the books. */
export interface LedgerClient {
  /** Missing when nobody is there to do it. */
  readonly work?: WorkClient;
  /** The books as this person may see them. */
  load(readerId: string): Promise<Books>;
  execute(request: Request): Promise<Outcome>;
}

/** A client whose books are made up, so they can be thrown away. */
export interface SampleClient extends LedgerClient {
  /** The next `load` finds the company as it started. */
  reset(): Promise<void>;
}
