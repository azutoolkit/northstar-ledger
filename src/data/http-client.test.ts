import { beforeEach, describe, expect, it } from "vitest";
import { Refused, type Request, Unreachable } from "./client";
import { HttpLedgerClient } from "./http-client";
import { SignedOut } from "./server";

interface Sent {
  readonly url: string;
  readonly headers: Headers;
}

let sent: Sent[] = [];
let signedOut = 0;
const request: Request = { key: "key-00000001", actorId: "tom", command: { type: "undo", proposalId: "a/b", revision: 3 } };

function open(answer: (sent: Sent) => Response | Promise<Response>, reachable = true) {
  const send: typeof fetch = async (url, init) => {
    const one = { url: String(url), headers: new Headers(init?.headers) };
    sent.push(one);
    return answer(one);
  };
  return new HttpLedgerClient({ fetch: send, reachable: () => reachable, onSignedOut: () => (signedOut += 1) });
}

beforeEach(() => {
  sent = [];
  signedOut = 0;
});

describe("the server client", () => {
  it("sends a command as the person who gave it, under its key", async () => {
    await open(() => Response.json({ kind: "reopened" })).execute(request);
    expect(sent.map(({ url }) => url)).toEqual(["/v1/proposals/a%2Fb/undo"]);
    expect(sent[0]?.headers.get("x-northstar-person")).toBe("tom");
    expect(sent[0]?.headers.get("x-requested-with")).toBe("northstar");
    expect(sent[0]?.headers.get("idempotency-key")).toBe("key-00000001");
  });

  it("says so when the session is over, instead of asking again", async () => {
    const client = open(() => Response.json({}, { status: 401 }));
    await expect(client.load("tom")).rejects.toBeInstanceOf(SignedOut);
    await expect(client.execute(request)).rejects.toBeInstanceOf(SignedOut);
    expect({ signedOut, sent: sent.length }).toEqual({ signedOut: 2, sent: 2 });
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
