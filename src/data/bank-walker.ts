import { counterpartOf } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import type { Command } from "@/ledger/commands";
import { Walker } from "./walker";

/** Also thinks of things to do to lines that the bank took back. */
export class BankWalker extends Walker {
  private onTakenBack(books: Books): Command {
    const taker = this.pick(books.bankLines.filter(({ takesBack }) => takesBack));
    const taken = counterpartOf(books, taker) ?? taker;
    const [line, other] = this.chance(0.5) ? [taker, taken] : [taken, taker];
    const on = { lineId: line.id, revision: this.revision(line) };
    if (line.match) return { type: "unmatch_bank_line", ...on };
    return { type: "match_bank_line", ...on, match: { kind: "cancel", lineId: this.chance(0.1) ? "gone" : this.chance(0.1) ? this.pick(books.bankLines).id : other.id } };
  }

  override next(books: Books): Command {
    return this.chance(0.35) ? this.onTakenBack(books) : super.next(books);
  }
}
