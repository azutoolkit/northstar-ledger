import type { Person } from "@/ledger/books";
import { ask } from "./server";

/** Who is signed in, and what time it is in their books. */
export interface SessionShown {
  readonly person: Person;
  readonly company: string;
  readonly sample: boolean;
  readonly twoStep: boolean;
  readonly now: string;
}

export interface LinkShown {
  readonly kind: "INVITATION" | "RESET";
  readonly name: string;
  readonly email: string;
  readonly company: string;
}

export { AccountRefused, SignedOut } from "./server";

/** Everything around getting in. Each throws `AccountRefused` with words for people, or `Unreachable`. */
export const accounts = {
  session: async (): Promise<SessionShown> => (await (await ask("GET", "/v1/session")).json()) as SessionShown,
  offersSample: async (): Promise<boolean> => ((await (await ask("GET", "/v1/door")).json()) as { sample: boolean }).sample,
  startSample: async (): Promise<void> => void (await ask("POST", "/v1/sample", {})),
  signIn: async (email: string, password: string, code?: string): Promise<void> => void (await ask("POST", "/v1/session", { email, password, ...(code ? { code } : {}) })),
  signOut: async (): Promise<void> => void (await ask("DELETE", "/v1/session")),
  forgot: async (email: string): Promise<void> => void (await ask("POST", "/v1/password-resets", { email })),
  lookAtLink: async (token: string): Promise<LinkShown> => (await (await ask("POST", "/v1/links/look", { token })).json()) as LinkShown,
  /** True when this also signed them in. Without it, a code is still needed. */
  useLink: async (token: string, password: string): Promise<boolean> => {
    const response = await ask("POST", "/v1/links/use", { token, password });
    return ((await response.json()) as { signedIn: boolean }).signedIn;
  },
};
