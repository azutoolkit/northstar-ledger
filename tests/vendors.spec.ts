import { readFile } from "node:fs/promises";
import { type Locator, type Page, expect, test } from "@playwright/test";
import { enterOffice } from "./office";
import { ON_SERVER, drawer, expectAccessible, openRow, row, savedBooks, visit } from "./support";

const vendorNamed = async (page: Page, name: string) => (await savedBooks(page))?.vendors.find((vendor) => vendor.name === name);

async function fillBill(sheet: Locator, { number, description, amount, account }: Readonly<Record<"number" | "description" | "amount" | "account", string>>): Promise<void> {
  await sheet.getByLabel("Bill number").fill(number);
  await sheet.getByLabel("Description 1").fill(description);
  await sheet.getByLabel("Amount 1").fill(amount);
  await sheet.getByLabel("Account 1").selectOption(account);
}

test("a vendor is added by hand, and changed", async ({ page }) => {
  await visit(page, "/vendors");
  await expect(page.getByRole("link", { name: /Tidewater Packaging.*paid this year/ })).toBeVisible();
  await page.getByRole("button", { name: "Add a vendor" }).click();
  const sheet = drawer(page);
  await sheet.getByLabel("Name, as on their bills").fill("TIDEWATER PACKAGING");
  await sheet.getByRole("button", { name: "Add vendor" }).click();
  await expect(sheet.getByRole("alert")).toHaveText("Tidewater Packaging is a vendor already.");
  await sheet.getByLabel("Name, as on their bills").fill("Pell & Sons Electric");
  await sheet.getByLabel("Email").fill("office@pell.example");
  await sheet.getByLabel("Days to pay").fill("14");
  await sheet.getByRole("button", { name: "Add vendor" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Pell & Sons Electric" })).toBeVisible();
  await expect.poll(() => vendorNamed(page, "Pell & Sons Electric")).toMatchObject({ email: "office@pell.example", termsDays: 14 });

  await page.getByRole("button", { name: "Change details" }).click();
  await page.getByLabel("Phone").fill("call me");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("This is not a phone number.")).toBeVisible();
  await page.getByLabel("Phone").fill("+1 206 555 0147");
  await expectAccessible(page);
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("+1 206 555 0147")).toBeVisible();
  await expect.poll(async () => (await vendorNamed(page, "Pell & Sons Electric"))?.phone).toBe("+1 206 555 0147");
});

test("a payment by card counts for no 1099", async ({ page }) => {
  await visit(page, "/reports/1099");
  await expect(page.getByRole("heading", { level: 2, name: /^Paid in 20/ })).toBeVisible();
  const section = page.getByRole("region", { name: "Get a form" }).or(page.locator("section").filter({ has: page.getByRole("heading", { name: "Get a form" }) }));
  const vendor = section.getByRole("button").first();
  const before = await vendor.innerText();
  await vendor.click();
  const mark = section.getByRole("checkbox").first();
  await expect(mark).not.toBeChecked();
  await expectAccessible(page);
  await mark.click();
  await expect(page.getByText("by card", { exact: false }).first()).toBeVisible();
  await expect.poll(() => vendor.innerText().catch(() => "")).not.toBe(before);
  const download = page.waitForEvent("download");
  await page.getByRole("button", { name: "Download as a spreadsheet" }).click();
  expect(await readFile(await (await download).path(), "utf8")).toContain('"Paid by card"');
});

test("a vendor who was paid for rent asks to be decided on", async ({ page }) => {
  await visit(page, "/vendors/tidewater");
  await page.getByRole("button", { name: "Change the 1099" }).click();
  await page.getByText("Rent", { exact: true }).click();
  await expect(page.getByText(/property manager gets none/)).toBeVisible();
  await page.getByLabel("Legal name, as on their W-9").fill("Tidewater Packaging Partners");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("1099-MISC, for rent")).toBeVisible();
  await expect.poll(() => vendorNamed(page, "Tidewater Packaging")).toMatchObject({ taxForm: "RENT", legalName: "Tidewater Packaging Partners" });
  await expect(page.getByRole("button", { name: "Enter tax number" })).toHaveCount(ON_SERVER ? 1 : 0);
});

test("a bill is typed in and waits for a person", async ({ page }) => {
  await visit(page, "/vendors/tidewater");
  test.skip(!ON_SERVER, "A bill is checked on the server only");
  await page.getByRole("button", { name: "Type in a bill" }).click();
  const sheet = drawer(page);
  await sheet.getByRole("button", { name: "Send to the queue" }).click();
  await expect(sheet.getByRole("alert")).toHaveText("Enter the number of the bill.");
  await fillBill(sheet, { number: "HAND-1", description: "Boxes", amount: "120.00", account: "5050" });
  await sheet.getByRole("button", { name: "Add line" }).click();
  await sheet.getByLabel("Description 2").fill("Shelves");
  await sheet.getByLabel("Amount 2").fill("80.00");
  await sheet.getByLabel("Account 2").selectOption("1510");
  await expect(sheet.getByText("200.00")).toBeVisible();
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Send to the queue" }).click();
  await expect(page.getByText("Bill HAND-1 goes to the queue")).toBeVisible();
  await page.goto("/");
  await expect(row(page, "Tidewater Packaging", "200.00")).toBeVisible({ timeout: 15_000 });
  await openRow(page, "Tidewater Packaging", "200.00");
  await expect(sheet.getByRole("heading", { name: "Typed in, without a document" })).toBeVisible();
  await expectAccessible(page);
});

test("the full tax numbers need the password again", async ({ page }) => {
  test.skip(!ON_SERVER, "Tax numbers are kept on the server only");
  test.setTimeout(60_000);
  await enterOffice(page);
  await page.goto("/bills");
  await page.getByRole("button", { name: "Type in a bill" }).click();
  const sheet = drawer(page);
  await sheet.getByLabel("Vendor").selectOption("new");
  await sheet.getByLabel("Name of the new vendor").fill("Rosa Quint");
  await fillBill(sheet, { number: "7", description: "Repair of the roof", amount: "2,400.00", account: "5040" });
  await sheet.getByRole("button", { name: "Send to the queue" }).click();
  await expect(sheet).toHaveCount(0);
  await page.goto("/");
  await expect(row(page, "Rosa Quint")).toBeVisible({ timeout: 15_000 });
  await openRow(page, "Rosa Quint");
  await sheet.getByRole("button", { name: /approve/i }).click();
  await expect.poll(async () => (await savedBooks(page))?.bills.length).toBe(1);
  await page.goto("/bills");
  await openRow(page, "Rosa Quint");
  await sheet.getByRole("button", { name: /record.*payment|mark.*paid/i }).click();
  await sheet.getByRole("button", { name: "Record payment" }).click();
  await expect.poll(async () => (await savedBooks(page))?.billPayments.length).toBe(1);

  await page.goto("/reports/1099");
  await page.getByRole("button", { name: /Rosa Quint/ }).click();
  await page.getByRole("link", { name: "Say whether they get a form" }).click();
  await page.getByRole("button", { name: "Change the 1099" }).click();
  await page.getByText("Services", { exact: true }).click();
  await page.getByLabel("Legal name, as on their W-9").fill("Rosa M. Quint");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await page.getByRole("button", { name: "Enter tax number" }).click();
  await page.getByText("A person (SSN, ITIN)").click();
  await page.getByLabel("Tax number, from their W-9").fill("000-12-3456");
  await page.getByRole("button", { name: "Save tax number" }).click();
  await expect(page.getByRole("alert").filter({ hasText: /\w/ })).toBeVisible();
  await page.getByLabel("Tax number, from their W-9").fill("219-09-9999");
  await expectAccessible(page);
  await page.getByRole("button", { name: "Save tax number" }).click();
  await expect(page.getByText("Ends in 9999, of a person")).toBeVisible();
  expect(await page.content()).not.toContain("21909");

  await page.goto("/reports/1099");
  await page.getByRole("button", { name: "File with full tax numbers" }).click();
  await sheet.getByLabel("Your password").fill("not my password at all");
  await sheet.getByRole("button", { name: "Download" }).click();
  await expect(sheet.getByRole("alert")).toHaveText("The password is not right.");
  await expectAccessible(page);
  await sheet.getByLabel("Your password").fill("a long enough password");
  const download = page.waitForEvent("download");
  await sheet.getByRole("button", { name: "Download" }).click();
  const file = await readFile(await (await download).path(), "utf8");
  expect(file).toContain("219-09-9999");
  expect(file).toContain('"2400.00"');
  await expect(page.getByRole("region", { name: "Files with full tax numbers" }).getByRole("listitem")).toHaveCount(1);
  await expectAccessible(page);
});
