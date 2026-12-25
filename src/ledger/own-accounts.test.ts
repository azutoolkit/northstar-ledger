import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { Walker } from "@/data/walker";
import { type AccountCode, SYSTEM_CHART, accountName, billableAccounts, directAccounts, findAccount, isAccountCode, revenueAccounts, typedAccounts } from "./accounts";
import type { Books } from "./books";
import { type Command, applyCommand } from "./commands";
import { invoiceTotal } from "./invoices";
import { balanceOf } from "./journal";
import { suggestMatch } from "./matching";
import { cents } from "./money";
import { paperOf } from "./paper";
import { statementsOf, totalsOf, unusedUp } from "./statements";

const code = (text: string): AccountCode => {
  if (!isAccountCode(text)) throw new Error(`${text} is not an account number`);
  return text;
};
const run = (books: Books, command: Command, actorId = "elena") => applyCommand(books, command, { actorId, now: NOW });
const done = (books: Books, ...commands: readonly Command[]): Books =>
  commands.reduce((before, command) => {
    const result = run(before, command);
    if (!result.ok) throw new Error(result.error.message);
    return result.value.books;
  }, books);
const why = (books: Books, command: Command, actorId?: string): string => {
  const result = run(books, command, actorId);
  return result.ok ? "done" : result.error.message;
};
const pending = (books: Books) => {
  const proposal = books.proposals.find(({ status, creditId, billNumber }) => status === "PENDING" && !creditId && billNumber.toLowerCase() !== "tp-20418");
  if (!proposal) throw new Error("Nothing waits in the sample");
  return proposal;
};

const books = done(sampleBooks(),
  { type: "add_account", code: "1530", name: "Vans", purpose: "LASTING" },
  { type: "add_account", code: "1060", name: "Deposits paid" },
  { type: "add_account", code: "2510", name: "Owner's loan", purpose: "LOAN" },
  { type: "add_account", code: "3030", name: "Second owner" },
  { type: "add_account", code: "4030", name: " Repairs\tfor others " },
  { type: "add_account", code: "65001", name: "Sampling costs" },
);

describe("accounts a company adds", () => {
  it("stand in the order of their numbers, with a clean name", () => {
    const codes = books.accounts.map((account) => account.code);
    expect(codes).toEqual([...codes].sort());
    expect(findAccount(books.accounts, "4030")).toEqual({ code: "4030", name: "Repairs for others" });
    expect(findAccount(books.accounts, "1530")).toEqual({ code: "1530", name: "Vans", purpose: "LASTING" });
  });

  it("can be chosen where their kind fits", () => {
    const own = (accounts: typeof books.accounts) => accounts.map((account) => account.code).filter((one) => !findAccount(SYSTEM_CHART, one));
    expect(own(billableAccounts(books.accounts))).toEqual(["1060", "1530", "65001"]);
    expect(own(directAccounts(books.accounts))).toEqual(["2510", "3030", "4030", "65001"]);
    expect(own(revenueAccounts(books.accounts))).toEqual(["4030"]);
    expect(own(typedAccounts(books.accounts))).toEqual(["1060", "1530", "2510", "3030", "4030", "65001"]);
  });

  it("need a number and a name of their own", () => {
    const add = (number: string, name: string, purpose?: "LASTING" | "LOAN"): Command => ({ type: "add_account", code: number, name, ...(purpose ? { purpose } : {}) });
    expect(why(books, add("123", "Short"))).toBe("An account number has 4 to 6 digits and does not start with 0.");
    expect(why(books, add("0123", "Zero"))).toBe("An account number has 4 to 6 digits and does not start with 0.");
    expect(why(books, add("5010", "Tools"))).toBe("5010 is Software already.");
    expect(why(books, add("2300", "Deposits"))).toBe("2300 is kept free for an account Northstar will need. Choose another number.");
    expect(why(books, add("5120", "SOFTWARE"))).toBe("5010 is called Software already.");
    expect(why(books, add("5120", "pay.evil.example"))).toContain("Give the account a name");
    expect(why(books, add("5120", "Vans", "LASTING"))).toBe("Only an asset can be kept for years, and only a liability can be a loan.");
  });

  it("are changed by an owner only", () => {
    const tom = books.people.map((person) => (person.id === "tom" ? { ...person, access: "BOOKKEEPER" as const } : person));
    expect(why({ ...books, people: tom }, { type: "add_account", code: "5120", name: "Tools" }, "tom")).toBe("Only an owner can change the accounts.");
  });
});

describe("a name", () => {
  it("can change for every account, and nothing else about it does", () => {
    const renamed = done(books, { type: "change_account", code: "1010", name: "Main bank account", retired: false }, { type: "change_account", code: code("1530"), name: "Vehicles", retired: false });
    expect(accountName(renamed.accounts, "1010")).toBe("Main bank account");
    expect(findAccount(renamed.accounts, "1530")).toEqual({ code: "1530", name: "Vehicles", purpose: "LASTING" });
  });
});

describe("an account that is retired", () => {
  const retire = (account: AccountCode, retired = true): Command => ({ type: "change_account", code: account, name: accountName(books.accounts, account), retired });

  it("cannot be chosen, and comes back", () => {
    const retired = done(books, retire(code("65001")), retire("5070"));
    expect(billableAccounts(retired.accounts).some((account) => ["65001", "5070"].includes(account.code))).toBe(false);
    const { id, revision, amount, postingDate, dueDate } = pending(retired);
    expect(why(retired, { type: "approve", proposalId: id, revision, terms: { amount, account: code("65001"), postingDate, dueDate } })).toBe("Sampling costs is retired. Choose another account.");
    expect(done(retired, retire(code("65001"), false)).accounts).toEqual(done(books, retire("5070")).accounts);
  });

  it("is not one the rules post to", () => {
    for (const account of ["1010", "1015", "1020", "1025", "1030", "2010", "2020", "2100", "4010", "4020", "5030", "5050"] as const) {
      expect(why(books, retire(account))).toBe(`Northstar posts to ${accountName(books.accounts, account)} by itself, so it cannot be retired.`);
    }
  });

  it("is not one that something waits with", () => {
    expect(why(books, retire(pending(books).account))).toMatch(/^(A bill that waits in the queue uses|Northstar posts to) /);
    const customerId = books.customers[0]?.id ?? "";
    const item = { description: "Grinder", quantity: 1, unitPrice: cents(100), account: code("4030") };
    const drafted = done(books, { type: "save_invoice", invoiceId: "d", revision: 0, terms: { customerId, issueDate: TODAY, dueDate: TODAY, taxBps: 0, items: [item] } });
    expect(why(drafted, retire(code("4030")))).toBe("A draft invoice uses Repairs for others. Change it there first.");
    expect(why(drafted, { type: "remove_account", code: code("4030") })).toBe("A draft invoice uses Repairs for others. Change it there first.");
  });
});

describe("removing", () => {
  it("is for own accounts nothing was booked to", () => {
    expect(done(books, { type: "remove_account", code: code("65001") }).accounts.some((account) => account.code === "65001")).toBe(false);
    expect(why(books, { type: "remove_account", code: "5080" })).toBe("Accounts that came with Northstar can be retired, but not removed.");
    expect(why(books, { type: "remove_account", code: code("5999") })).toBe("There is no account 5999.");
    const booked = done(books, { type: "record_vendor_credit", creditId: "vc-own", vendorId: "tidewater", number: "CR-9", on: TODAY, amount: cents(500), account: code("65001"), reason: "Returned" });
    expect(balanceOf(booked, code("65001"))).toBe(-500);
    expect(why(booked, { type: "remove_account", code: code("65001") })).toBe("These books name Sampling costs already, so it can only be retired.");
    const { id, revision } = pending(books);
    const charged = { ...books, proposals: books.proposals.map((one) => (one.id === id ? { ...one, account: code("65001") } : one)) };
    expect(why(charged, { type: "remove_account", code: code("65001") })).toBe("A bill that waits in the queue uses Sampling costs. Change it there first.");
    const refused = done(charged, { type: "reject", proposalId: id, revision, reason: "Not ours" });
    expect(why(refused, { type: "remove_account", code: code("65001") })).toBe("These books name Sampling costs already, so it can only be retired.");
  });
});

describe("an invoice", () => {
  const invoice = (items: readonly (readonly [string, number, AccountCode?])[]): Command => ({
    type: "finalize_invoice", invoiceId: "own", revision: 0,
    terms: {
      customerId: books.customers[0]?.id ?? "", issueDate: TODAY, dueDate: TODAY, taxBps: books.policy.salesTaxBps,
      items: items.map(([description, price, account]) => ({ description, quantity: 1, unitPrice: cents(price), ...(account ? { account } : {}) })),
    },
  });

  it("goes to the revenue of each item, and to Sales Revenue without one", () => {
    const result = run(books, invoice([["Beans", 10_000], ["Grinder", 5_000, code("4030")], ["Kegs", 2_000, "4010"]]));
    if (!result.ok || result.value.outcome.kind !== "invoice") throw new Error("Not finalized");
    const { entry, invoice: issued } = result.value.outcome;
    expect(entry?.lines.map(({ account, debit, credit }) => [account, debit, credit])).toEqual([
      ["1020", invoiceTotal(issued), 0], ["4010", 0, 12_000], ["4030", 0, 5_000], ["2100", 0, invoiceTotal(issued) - 17_000],
    ]);
    expect(issued.items.map(({ account }) => account)).toEqual([undefined, "4030", undefined]);
  });

  it("is not for anything but revenue", () => {
    expect(why(books, invoice([["Beans", 100, "4020"]]))).toBe("An invoice cannot be for Sales Returns.");
    expect(why(books, invoice([["Beans", 100, code("65001")]]))).toBe("An invoice cannot be for Sampling costs.");
    expect(why(books, invoice([["Beans", 100, code("4999")]]))).toBe("There is no account 4999.");
  });
});

describe("statements with own accounts", () => {
  it("say what they said before when there are none", () => {
    expect(statementsOf(SYSTEM_CHART).map(({ title, parts }) => [title, ...parts.map(({ lines }) => lines.map(({ label }) => label))])).toMatchSnapshot();
  });

  it("balance after everything, and agree on the cash", () => {
    for (let seed = 1; seed <= 12; seed += 1) {
      const walker = new Walker(seed);
      let now: Books = books;
      for (let step = 0; step < 60; step += 1) {
        const applied = applyCommand(now, walker.next(now), { actorId: walker.actor(), now: NOW });
        if (applied.ok) now = applied.value.books;
      }
      const totals = totalsOf(now.journal, "2026-10-01", "2026-12-31");
      const [, balance, cash] = statementsOf(now.accounts);
      expect(balance?.parts[0]?.total.of(totals)).toBe(balance?.parts.at(-1)?.total.of(totals));
      expect(cash?.parts.at(-1)?.total.of(totals)).toBe(balanceOf(now, "1010"));
      expect(now.journal.flatMap(({ lines }) => lines).every(({ account }) => findAccount(now.accounts, account))).toBe(true);
    }
  });

  it("put what lasts and what was borrowed where it belongs in the cash flow", () => {
    const cash = statementsOf(books.accounts).at(-1);
    const labels = cash?.parts.map(({ lines }) => lines.map(({ account }) => account));
    expect(labels?.[1]).toEqual(["1510", "1530"]);
    expect(labels?.[2]).toEqual(["2500", "2510", "3010", "3020", "3030"]);
    expect(labels?.[0]).toContain("1060");
  });

  it("count what lasts among the things that wear out", () => {
    const totals = totalsOf([], "2026-12-01", "2026-12-31");
    expect(unusedUp(books.accounts, { ...totals, moved: { [code("1530")]: cents(500), [code("1060")]: cents(70) } })).toBe(500);
  });
});

describe("a retired account", () => {
  it("is not suggested for a bank line like the last one", () => {
    const like = books.bankLines.find((line) => line.match?.how.kind === "account");
    if (!like) throw new Error("The sample has no such line");
    const { match: _, ...rest } = like;
    const line = { ...rest, id: "line-next", amount: cents(like.amount - 7) };
    const grown = { ...books, bankLines: [...books.bankLines, line] };
    expect(suggestMatch(grown, line)?.reason).toBe("The same as last time");
    const account = like.match?.how.kind === "account" ? like.match.how.account : "";
    const retired = { ...grown, accounts: books.accounts.map((one) => (one.code === account ? { ...one, retired: true as const } : one)) };
    expect(suggestMatch(retired, line)?.reason).not.toBe("The same as last time");
  });
});

describe("an invoice on paper", () => {
  it("says nothing about accounts", () => {
    const [invoice] = books.invoices;
    if (!invoice) throw new Error("The sample has no invoice");
    const paper = paperOf(books, "Northstar", { ...invoice, items: invoice.items.map((item) => ({ ...item, account: code("4030") })) });
    expect(JSON.stringify(paper)).not.toContain("4030");
  });
});
