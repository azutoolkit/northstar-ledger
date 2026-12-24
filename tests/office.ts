import { execFileSync } from "node:child_process";
import { type Page, expect } from "@playwright/test";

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

/** Opens a company and signs its owner in. */
export async function enterOffice(page: Page): Promise<Office> {
  const office = openOffice();
  await page.goto(linkFor(office.email));
  await page.getByLabel(/^Password/).fill("a long enough password");
  await page.getByRole("button", { name: "Join" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible({ timeout: 15_000 });
  return office;
}
