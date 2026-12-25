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

  /** Two lines that cancel each other out, although the bank does not say so. */
  private onOpposite(books: Books): Command | null {
    const open = books.bankLines.filter(({ match, takesBack }) => !match && !takesBack);
    const pairs = open.flatMap((line) => open.filter((other) => other.amount + line.amount === 0).map((other) => ({ line, other })));
    if (pairs.length === 0) return null;
    const { line, other } = this.pick(pairs);
    return { type: "match_bank_line", lineId: line.id, revision: this.revision(line), match: { kind: "cancel", lineId: other.id } };
  }

  override next(books: Books): Command {
    const opposite = this.chance(0.15) ? this.onOpposite(books) : null;
    if (opposite) return opposite;
    return this.chance(0.35) ? this.onTakenBack(books) : super.next(books);
  }
}
