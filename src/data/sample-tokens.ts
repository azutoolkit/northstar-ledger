import { Unreachable } from "./client";

const TOKENS_KEY = "northstar:tokens";

type Tokens = Readonly<Record<string, string>>;
type Store = Pick<Storage, "getItem" | "setItem" | "removeItem">;

const isTokens = (value: unknown): value is Tokens =>
  typeof value === "object" && value !== null && Object.values(value).every((token) => typeof token === "string");

/**
 * Stands in for signing in. The server makes a sample company for this browser and gives a token to each person in it.
 * Real books will need real accounts, and a token that scripts cannot read.
 */
export class SampleTokens {
  private asking: Promise<Tokens> | undefined;

  constructor(
    private readonly store: Store,
    private readonly fetch: typeof globalThis.fetch,
  ) {}

  /** `fresh` starts a new company, because the server no longer knows this one. */
  async of(personId: string, fresh: boolean): Promise<string> {
    const saved = fresh ? undefined : this.read();
    const token = (saved ?? (await this.ask()))[personId];
    if (!token) throw new Error(`The sample company has nobody called ${personId}`);
    return token;
  }

  forget(): void {
    this.store.removeItem(TOKENS_KEY);
  }

  /** Requests that start together share one new company. */
  private ask(): Promise<Tokens> {
    this.asking ??= this.start().finally(() => {
      this.asking = undefined;
    });
    return this.asking;
  }

  private async start(): Promise<Tokens> {
    const response = await this.fetch("/v1/sample", { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" }).catch(() => null);
    const tokens: unknown = response?.ok ? await response.json() : null;
    if (!isTokens(tokens)) throw new Unreachable();
    this.store.setItem(TOKENS_KEY, JSON.stringify(tokens));
    return tokens;
  }

  private read(): Tokens | undefined {
    try {
      const saved: unknown = JSON.parse(this.store.getItem(TOKENS_KEY) ?? "null");
      return isTokens(saved) ? saved : undefined;
    } catch {
      return undefined;
    }
  }
}
