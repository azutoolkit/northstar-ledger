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

/** Everything the interface needs from whoever keeps the books. */
export interface LedgerClient {
  /** The books as this person may see them. */
  load(readerId: string): Promise<Books>;
  execute(request: Request): Promise<Outcome>;
}

/** A client whose books are made up, so they can be thrown away. */
export interface SampleClient extends LedgerClient {
  /** The next `load` finds the company as it started. */
  reset(): void;
}
