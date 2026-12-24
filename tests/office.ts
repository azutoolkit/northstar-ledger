import { execFileSync } from "node:child_process";

/** Runs the server's own command, as whoever operates it would. It reads the database from `DATABASE_URL`. */
const northstar = (...args: string[]): string => execFileSync("server/bin/northstar", args, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });

export interface Office {
  readonly name: string;
  readonly email: string;
}

/** A company with real books and nobody signed in. */
export function openOffice(): Office {
  const office = { name: "Marsh & Daughters", email: `ada-${crypto.randomUUID()}@office.example` };
  northstar("company:create", office.name, "Ada Marsh", office.email);
  return office;
}

/** The link an email would bring, without the host. */
export const linkFor = (email: string): string => new URL(northstar("link", email).trim().split("\n").at(-1) ?? "").href;
