import { Unreachable } from "./client";

/** The server does not know who is asking, or not as the person this page belongs to. */
export class SignedOut extends Error {
  override readonly name = "SignedOut";
  constructor() {
    super("You are signed out. Sign in again to go on.");
  }
}

/** The server said no to something around accounts. `code` says why, and the message is meant for people. */
export class AccountRefused extends Error {
  override readonly name = "AccountRefused";
  constructor(
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

const isRecord = (value: unknown): value is Record<string, unknown> => typeof value === "object" && value !== null;

/** Reads `{ error: { code, message } }`. */
export async function errorIn(response: Response): Promise<{ readonly code: string; readonly message: string }> {
  const body: unknown = await response.json().catch(() => null);
  const error = isRecord(body) && isRecord(body.error) ? body.error : {};
  return { code: String(error.code ?? ""), message: typeof error.message === "string" ? error.message : "" };
}

/** Other sites can make a browser send its cookie, and cannot add this. */
export const OURS = { "X-Requested-With": "northstar" } as const;

export type Method = "GET" | "POST" | "PUT" | "DELETE";

/** Asks about sessions and accounts. The browser adds the cookie, which scripts cannot read. */
export async function ask(method: Method, path: string, body?: object, extra: Readonly<Record<string, string>> = {}): Promise<Response> {
  const response = await fetch(path, {
    method,
    headers: { ...OURS, ...extra, ...(body ? { "Content-Type": "application/json" } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
    cache: "no-store",
  }).catch(() => {
    throw new Unreachable();
  });
  if (response.ok) return response;
  if (response.status >= 500) throw new Unreachable();
  const { code, message } = await errorIn(response);
  // Every refusal of the server has a code. Without one, something else answered: the server is not where it should be.
  if (!code) throw new Unreachable();
  throw code === "unauthorized" ? new SignedOut() : new AccountRefused(code, message || "That was not accepted.");
}
