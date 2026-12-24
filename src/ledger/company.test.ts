import { describe, expect, it } from "vitest";
import { sampleBooks } from "@/data/seed";
import { applyCommand } from "./commands";
import type { CompanyCommand } from "./company";

const NOW = "2026-12-24T14:20:00Z";
const run = (command: CompanyCommand, actorId = "elena") => applyCommand(sampleBooks(), command, { actorId, now: NOW });
const customer = { id: "c-new", name: " Harbor Inn ", termsDays: 14, email: " Pay@Harbor.example " };

describe("the company", () => {
  it("changes only what is named, for an owner", () => {
    const { policy } = sampleBooks();
    expect(run({ type: "change_policy", changes: { autoPost: !policy.autoPost } })).toMatchObject({ value: { books: { policy: { ...policy, autoPost: !policy.autoPost } } } });
    expect(run({ type: "change_policy", changes: { autoPost: false } }, "tom")).toMatchObject({ error: { code: "not_allowed" } });
  });

  it.each([{ minConfidence: 101 }, { minConfidence: 89.5 }, { salesTaxBps: -1 }, { autoLimit: 10_000_000_000 as never }])("refuses %j", (changes) => {
    expect(run({ type: "change_policy", changes })).toMatchObject({ error: { code: "invalid_input" } });
  });

  it("adds a customer once, tidied up", () => {
    const added = run({ type: "add_customer", customer }, "tom");
    expect(added).toMatchObject({ value: { outcome: { customer: { id: "c-new", name: "Harbor Inn", termsDays: 14, email: "pay@harbor.example" } } } });
    if (!added.ok) return;
    const again = applyCommand(added.value.books, { type: "add_customer", customer: { ...customer, id: "c-other", name: "HARBOR INN" } }, { actorId: "tom", now: NOW });
    expect(again).toMatchObject({ error: { message: "HARBOR INN is a customer already." } });
  });

  it.each([{ name: " " }, { email: "nobody" }, { termsDays: 400 }, { id: "a/b" }])("refuses a customer with %j", (wrong) => {
    expect(run({ type: "add_customer", customer: { ...customer, ...wrong } })).toMatchObject({ error: { code: "invalid_input" } });
  });

  it("changes a customer's terms and email, and keeps their name", () => {
    const [first] = sampleBooks().customers;
    const change = (terms: { readonly termsDays: number; readonly email?: string }, customerId = first?.id ?? "") => run({ type: "change_customer", customerId, ...terms }, "tom");
    expect(change({ termsDays: 45, email: " Pay@Harbor.example " })).toMatchObject({ value: { outcome: { customer: { id: first?.id, name: first?.name, termsDays: 45, email: "pay@harbor.example" } } } });
    const without = change({ termsDays: 45, email: "" });
    expect(without.ok && without.value.books.customers[0]).toEqual({ id: first?.id, name: first?.name, termsDays: 45 });
    expect(change({ termsDays: 366 })).toMatchObject({ error: { code: "invalid_input" } });
    expect(change({ termsDays: 45, email: "nobody" })).toMatchObject({ error: { code: "invalid_input" } });
    expect(change({ termsDays: 45 }, "c-0")).toMatchObject({ error: { code: "not_found" } });
  });
});
