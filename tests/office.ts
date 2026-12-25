import { execFileSync } from "node:child_process";
import { type Page, expect } from "@playwright/test";
import { drawer, openRow } from "./support";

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

/** Signs somebody in who was invited. */
export async function join(page: Page, email: string): Promise<void> {
  await page.goto(linkFor(email));
  await page.getByLabel(/^Password/).fill("a long enough password");
  await page.getByRole("button", { name: "Join" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible({ timeout: 15_000 });
}

/** Opens a company and signs its owner in. */
export async function enterOffice(page: Page): Promise<Office> {
  const office = openOffice();
  await join(page, office.email);
  return office;
}

/** Adds the first customer and finalizes an invoice over $18.50. Its drawer is open afterwards. */
export async function finalizeInvoice(page: Page): Promise<void> {
  await page.goto("/invoices?invoice=new");
  // Without any customer, the form for one is open already.
  await drawer(page).getByLabel("Name").fill("Harbor Inn");
  await drawer(page).getByLabel("Email, for invoices").fill("pay@harbor.example");
  await drawer(page).getByRole("button", { name: "Add customer" }).click();
  await drawer(page).getByLabel("Description").first().fill("Whole bean");
  await drawer(page).getByLabel("Price each").first().fill("18.50");
  await drawer(page).getByRole("button", { name: /^Finalize/ }).click();
  await expect(drawer(page)).toHaveCount(0);
  await openRow(page, "Harbor Inn", "Invoice 1001");
}

/** Connects a PayPal account through an app of its own. */
export async function connectPayPal(page: Page): Promise<void> {
  await page.goto("/settings/connections");
  const card = page.getByRole("listitem").filter({ has: page.getByRole("heading", { level: 3, name: "PayPal" }) });
  await card.getByRole("button", { name: "Connect", exact: false }).first().click();
  await card.getByLabel("Client ID").fill("an-app");
  await card.getByLabel("Secret").fill("good");
  await card.getByRole("button", { name: "Connect PayPal" }).click();
  await expect(card).toContainText("Account PPMARSH");
}

/** Connects a Square account, for one of its locations. */
export async function connectSquare(page: Page): Promise<void> {
  await page.goto("/settings/connections");
  const card = page.getByRole("listitem").filter({ has: page.getByRole("heading", { level: 3, name: "Square" }) });
  await card.getByRole("button", { name: "Connect Square", exact: true }).click();
  await page.getByRole("link", { name: "Allow" }).click();
  await card.getByLabel("Which location are these books for?").selectOption("Harbor Market");
  await card.getByRole("button", { name: "Use this location" }).click();
  await expect(card).toContainText("Marsh Coffee, Harbor Market");
}

const now = new Date();
const firstDay = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1)).toISOString().slice(0, 10);
const dayBefore = new Date(Date.parse(firstDay) - 86_400_000).toISOString().slice(0, 10);

/** The quickest way to a bill over $700.00: one that was open when the books began. */
export async function bringBill(page: Page): Promise<void> {
  await page.goto("/opening");
  await page.getByLabel("First month").selectOption(firstDay);
  await page.getByLabel("Bank balance").fill("700.00");
  await page.getByRole("button", { name: "Add a bill" }).click();
  const bill = page.getByRole("group", { name: "Bill 1" });
  await bill.getByLabel("Vendor").fill("Pine Supply");
  await bill.getByLabel("Number").fill("77");
  await bill.getByLabel("Date").fill(dayBefore);
  await bill.getByLabel("Due").fill(dayBefore);
  await bill.getByLabel("Still owed").fill("700.00");
  await page.getByRole("button", { name: "Post opening balances" }).click();
  await expect(page.getByText("These books begin on")).toBeVisible();
}

/** Says where that vendor is paid, and confirms it as the only person there. */
export async function confirmBank(page: Page): Promise<void> {
  await page.goto("/bills");
  const sheet = await openRow(page, "Pine Supply", "77");
  await sheet.getByRole("button", { name: "Enter bank details" }).click();
  await sheet.getByLabel("Routing number").fill("011401533");
  await sheet.getByLabel("Account number").fill("9988770042");
  await sheet.getByRole("button", { name: "Save bank details" }).click();
  // Nobody else may approve here, so whoever entered it calls the vendor.
  await sheet.getByRole("button", { name: "Confirm bank details" }).click();
  await sheet.getByLabel(/^Routing number/).fill("011401533");
  await sheet.getByLabel(/^Account number/).fill("9988770042");
  await sheet.getByRole("button", { name: "Confirm", exact: true }).click();
  await expect(sheet.getByText(/^Confirmed by/)).toBeVisible();
}
