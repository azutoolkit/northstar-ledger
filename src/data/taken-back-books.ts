import type { Books } from "@/ledger/books";
import { add, cents, sumBy } from "@/ledger/money";
import { TODAY } from "./clock";
import { sampleBooks } from "./seed";

/** The sample company after its bank took back a few lines, matched and not. For tests: a connected bank does this by itself. */
export function takenBackBooks(): Books {
  const books = sampleBooks();
  const some = [...books.bankLines.filter((line) => line.match).slice(-4), ...books.bankLines.filter((line) => !line.match)];
  const undoing = some.map(({ id, amount, description }) => ({
    id: `back-${id}`, on: TODAY, amount: cents(-amount), description: `Taken back by the bank: ${description}`, takesBack: id, revision: 1,
  }));
  return {
    ...books,
    bankLines: [...books.bankLines, ...undoing],
    bankBalance: add(books.bankBalance, sumBy(undoing, ({ amount }) => amount)),
  };
}
