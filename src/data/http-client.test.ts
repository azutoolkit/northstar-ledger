import { beforeEach, describe, expect, it } from "vitest";
import { Refused, type Request, Unreachable } from "./client";
import { HttpLedgerClient } from "./http-client";
import { SampleTokens } from "./sample-tokens";

interface Sent {
  readonly url: string;
  readonly headers: Headers;
}

const saved = new Map<string, string>();
const store = {
  getItem: (key: string) => saved.get(key) ?? null,
  setItem: (key: string, value: string) => void saved.set(key, value),
  removeItem: (key: string) => void saved.delete(key),
};
let sent: Sent[] = [];
let companies = 0;
const request: Request = { key: "key-00000001", actorId: "tom", command: { type: "undo", proposalId: "a/b", revision: 3 } };

/** A server that answers with `answer` everywhere but at the door that hands out tokens. */
function open(answer: (sent: Sent) => Response | Promise<Response>, reachable = true) {
  const send: typeof fetch = async (url, init) => {
    if (url === "/v1/sample") {
      companies += 1;
      return Response.json({ elena: `elena-${companies}`, tom: `tom-${companies}` }, { status: 201 });
    }
    const one = { url: String(url), headers: new Headers(init?.headers) };
    sent.push(one);
    return answer(one);
  };
  const tokens = new SampleTokens(store, send);
  return new HttpLedgerClient({ token: (id, fresh) => tokens.of(id, fresh), fetch: send, reachable: () => reachable });
}

beforeEach(() => {
  saved.clear();
  sent = [];
  companies = 0;
});

describe("the server client", () => {
  it("sends a command as the person who gave it, under its key", async () => {
    await open(() => Response.json({ kind: "reopened" })).execute(request);
    expect(sent.map(({ url }) => url)).toEqual(["/v1/proposals/a%2Fb/undo"]);
    expect(sent[0]?.headers.get("authorization")).toBe("Bearer tom-1");
    expect(sent[0]?.headers.get("idempotency-key")).toBe("key-00000001");
  });

  it("starts one company for requests that come together, and remembers it", async () => {
    const client = open(() => Response.json({}));
    await Promise.all([client.load("elena"), client.load("elena")]);
    await open(() => Response.json({})).load("tom");
    expect(companies).toBe(1);
  });

  it("starts over when the server no longer knows its company", async () => {
    const client = open(({ headers }) => Response.json({ company: "New" }, { status: headers.get("authorization") === "Bearer elena-1" ? 401 : 200 }));
    expect(await client.load("elena")).toEqual({ company: "New" });
    expect(companies).toBe(2);
  });

  it("passes on why the ledger said no", async () => {
    const answer = { error: { code: "stale", message: "This changed." } };
    const refused = await open(() => Response.json(answer, { status: 409 })).execute(request).catch((error: unknown) => error);
    expect(refused).toBeInstanceOf(Refused);
    expect(refused).toMatchObject({ reason: { code: "stale", message: "This changed." } });
  });

  it("does not show a refusal it cannot explain", async () => {
    const client = open(() => new Response("<h1>Nope</h1>", { status: 400 }));
    await expect(client.execute(request)).rejects.toThrow("The ledger did not accept this.");
  });

  it("can be tried again when the server fails, is gone, or is switched off", async () => {
    const gone = () => Promise.reject(new TypeError("fetch failed"));
    for (const client of [open(() => new Response("", { status: 502 })), open(gone), open(() => Response.json({}), false)]) {
      await expect(client.execute(request)).rejects.toBeInstanceOf(Unreachable);
    }
  });
});
