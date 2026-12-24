import type { Person } from "@/ledger/books";
import { type Method, ask } from "./server";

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

/** Somebody in the company. They have joined once they have chosen a password. */
export interface TeamMember {
  readonly person: Person;
  readonly joined: boolean;
}

export type Access = NonNullable<Person["access"]>;

/** Changes to a company are remembered under a key, like every command. */
const command = (method: Method, path: string, body: object = {}): Promise<Response> => ask(method, path, body, { "Idempotency-Key": crypto.randomUUID() });
const at = (person: Person): string => `/v1/people/${encodeURIComponent(person.id)}`;

/** Who may get into the company's books. Only an owner may change it. */
export const team = {
  members: async (): Promise<readonly TeamMember[]> => (await (await ask("GET", "/v1/people")).json()) as readonly TeamMember[],
  invite: async (name: string, email: string, access: Access): Promise<void> => void (await command("POST", "/v1/people", { name, email, access })),
  inviteAgain: async (person: Person): Promise<void> => void (await command("POST", `${at(person)}/invitation`)),
  change: async (person: Person, access: Access): Promise<void> => void (await command("PUT", at(person), { access })),
  remove: async (person: Person): Promise<void> => void (await command("DELETE", at(person))),
};

/** One's own account. Each change asks for the password again. */
export const security = {
  changePassword: async (password: string, newPassword: string): Promise<void> => void (await ask("POST", "/v1/password", { password, newPassword })),
  /** `address` is what an authenticator app reads from a QR code. */
  newSecret: async (): Promise<{ readonly secret: string; readonly address: string }> =>
    (await (await ask("POST", "/v1/two-step/secret", {})).json()) as { secret: string; address: string },
  /** Answers recovery codes, which are never shown again. */
  turnOnCodes: async (password: string, secret: string, code: string): Promise<readonly string[]> =>
    ((await (await ask("POST", "/v1/two-step", { password, secret, code })).json()) as { codes: string[] }).codes,
  turnOffCodes: async (password: string): Promise<void> => void (await ask("POST", "/v1/two-step/off", { password })),
};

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
