import type { Person, Vendor } from "@/ledger/books";
import type { Paper } from "@/ledger/paper";
import type { Service } from "@/ledger/payouts";
import type { TaxFile } from "@/ledger/vendor-tax";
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

/** What a private link shows. The picture comes along as a data address. `services` are those it can be paid with. */
export interface SharedInvoice {
  readonly paper: Paper;
  readonly logo?: string;
  readonly services: readonly Service[];
  /** Somebody paid, and the money is not certain yet. */
  readonly confirming: boolean;
}

export type Access = NonNullable<Person["access"]>;

/** Whose page this is. The server refuses when somebody else has signed in since, in another tab. */
const pageOf = (personId: string) => ({ "X-Northstar-Person": personId });
const at = (person: Person): string => `/v1/people/${encodeURIComponent(person.id)}`;

/** Who may get into the company's books. Only an owner may change it. */
export const teamOf = (personId: string) => {
  /** Changes to a company are remembered under a key, like every command. */
  const command = (method: Method, path: string, body: object = {}, code = ""): Promise<Response> =>
    ask(method, path, body, { ...pageOf(personId), "Idempotency-Key": crypto.randomUUID(), ...(code ? { "X-Northstar-Code": code } : {}) });
  return {
    members: async (): Promise<readonly TeamMember[]> => (await (await ask("GET", "/v1/people", undefined, pageOf(personId))).json()) as readonly TeamMember[],
    invite: async (name: string, email: string, access: Access, code: string): Promise<void> => void (await command("POST", "/v1/people", { name, email, access }, code)),
    inviteAgain: async (person: Person): Promise<void> => void (await command("POST", `${at(person)}/invitation`)),
    change: async (person: Person, access: Access, code: string): Promise<void> => void (await command("PUT", at(person), { access }, code)),
    renameCompany: async (name: string): Promise<void> => void (await command("PUT", "/v1/company", { name })),
    remove: async (person: Person): Promise<void> => void (await command("DELETE", at(person))),
  };
};

export type Team = ReturnType<typeof teamOf>;

/** One's own name, as others see it on approvals. */
export const renameSelf = async (personId: string, name: string): Promise<void> => void (await ask("PUT", "/v1/me", { name }, pageOf(personId)));

export type TaxNumberKind = NonNullable<Vendor["taxNumberKind"]>;

/** The full tax numbers of vendors. They are sent once and never come back, but in the file. */
export const taxNumbersOf = (personId: string) => {
  const at = (vendorId: string): string => `/v1/vendors/${encodeURIComponent(vendorId)}/tax-number`;
  return {
    enter: async (vendorId: string, number: string, kind: TaxNumberKind): Promise<void> => void (await ask("PUT", at(vendorId), { number, kind }, pageOf(personId))),
    remove: async (vendorId: string): Promise<void> => void (await ask("DELETE", at(vendorId), {}, pageOf(personId))),
    /** Who took such a file, the newest first. Only an owner may ask. */
    files: async (): Promise<readonly TaxFile[]> => (await (await ask("GET", "/v1/vendor-tax-files", undefined, pageOf(personId))).json()) as readonly TaxFile[],
    /** The 1099 list of a year as the text of a CSV file. The server writes down who took it. */
    file: async (year: number, password: string, code: string): Promise<string> =>
      (await ask("POST", "/v1/vendor-tax-files", { year, password, ...(code ? { code } : {}) }, pageOf(personId))).text(),
  };
};

/** What protects one's own account. Each change asks for the password again. */
export const securityOf = (personId: string) => {
  const change = (path: string, body: object): Promise<Response> => ask("POST", path, body, pageOf(personId));
  return {
    changePassword: async (password: string, newPassword: string): Promise<void> => void (await change("/v1/password", { password, newPassword })),
    /** `address` is what an authenticator app reads from a QR code. */
    newSecret: async (): Promise<{ readonly secret: string; readonly address: string }> =>
      (await (await change("/v1/two-step/secret", {})).json()) as { secret: string; address: string },
    /** Answers recovery codes, which are never shown again. */
    turnOnCodes: async (password: string, secret: string, code: string): Promise<readonly string[]> =>
      ((await (await change("/v1/two-step", { password, secret, code })).json()) as { codes: string[] }).codes,
    turnOffCodes: async (password: string, code: string): Promise<void> => void (await change("/v1/two-step/off", { password, code })),
  };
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

/** For whoever holds an invoice's link, and has no account. */
export const sharedInvoices = {
  look: async (token: string): Promise<SharedInvoice> => (await (await ask("POST", "/v1/shared-invoices/look", { token })).json()) as SharedInvoice,
  /** The page at the service where the whole amount due is paid. */
  pay: async (token: string, service: Service): Promise<string> =>
    ((await (await ask("POST", "/v1/shared-invoices/pay", { token, service })).json()) as { address: string }).address,
  /** Has the server ask the services now, and answers the invoice as it is then. */
  confirm: async (token: string): Promise<SharedInvoice> => (await (await ask("POST", "/v1/shared-invoices/confirm", { token })).json()) as SharedInvoice,
  pdf: async (token: string): Promise<Blob> => (await ask("POST", "/v1/shared-invoices/pdf", { token })).blob(),
};
