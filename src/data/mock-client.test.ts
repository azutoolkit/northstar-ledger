import { beforeEach, describe, expect, it } from "vitest";
import { Refused, type Request, Unreachable } from "./client";
import { MockLedgerClient, STORAGE_KEY } from "./mock-client";

const saved = new Map<string, string>();
const store = {
  getItem: (key: string) => saved.get(key) ?? null,
  setItem: (key: string, value: string) => void saved.set(key, value),
  removeItem: (key: string) => void saved.delete(key),
};
const request: Request = { key: "k1", actorId: "elena", command: { type: "approve", proposalId: "p-meridian", revision: 1 } };
let online = true;
const open = () => new MockLedgerClient({ store, latency: () => 0, reachable: () => online });

beforeEach(() => {
  saved.clear();
  online = true;
});

describe("the sample client", () => {
  it("remembers decisions across visits, and forgets them on reset", async () => {
    const before = (await open().load()).journal.length;
    await open().execute(request);
    expect((await open().load()).journal.length).toBe(before + 1);
    open().reset();
    expect((await open().load()).journal.length).toBe(before);
  });

  it("answers a repeated request the same way without posting twice", async () => {
    const client = open();
    const first = await client.execute(request);
    const after = (await client.load()).journal.length;
    expect(await client.execute(request)).toEqual(first);
    expect((await client.load()).journal.length).toBe(after);
  });

  it("tells a refusal from a failure to connect", async () => {
    const client = open();
    online = false;
    await expect(client.execute(request)).rejects.toBeInstanceOf(Unreachable);
    online = true;
    await client.execute(request);
    await expect(client.execute({ ...request, key: "k2" })).rejects.toBeInstanceOf(Refused);
  });

  it.each(["not json", "{}", '{"books":{},"receipts":{}}'])("starts fresh from a broken save: %s", async (text) => {
    saved.set(STORAGE_KEY, text);
    expect((await open().load()).company).toBe("Fernhill Coffee");
  });
});
