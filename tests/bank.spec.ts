import { type Page, expect, test } from "@playwright/test";
import { STORAGE_KEY } from "../src/data/mock-client";
import { drawer, openRow, row, setOutage, visit } from "./support";

const show = (page: Page, filter: string) => page.getByRole("main").getByText(filter, { exact: true }).click();
const match = (page: Page) => drawer(page).getByRole("button", { name: "Match" });

test("matching every line brings the bank and the ledger together", async ({ page }) => {
  await visit(page, "/bank");
  await expect(page.getByText(/more than the ledger/)).toBeVisible();
  const transfer = await openRow(page, "TRANSFER REF 88213", "Nothing explains this yet");
  await expect(match(page)).toBeDisabled();
  await transfer.getByText("Other", { exact: true }).click();
  await transfer.getByLabel("Account").selectOption({ label: "4010 Sales Revenue" });
  await match(page).click();
  for (const name of ["PARALLEL", "HALCYON", "OAKLINE", "SERVICE FEE"]) {
    await expect(drawer(page)).toHaveCount(0);
    await openRow(page, name);
    await page.keyboard.press("m");
  }
  await expect(page.getByText("In the bank, and the ledger agrees")).toBeVisible();
  await expect(page.getByText("Everything is matched")).toBeVisible();
  // The screen is ahead of the save.
  const saved = () => page.evaluate((key) => Object.keys((JSON.parse(localStorage.getItem(key) ?? "{}") as { receipts?: object }).receipts ?? {}).length, STORAGE_KEY);
  await expect.poll(saved).toBe(5);
  await page.reload();
  await expect(page.getByText("In the bank, and the ledger agrees")).toBeVisible();
});

test("one deposit pays two invoices, and Undo takes both back", async ({ page }) => {
  await visit(page, "/bank");
  const sheet = await openRow(page, "PARALLEL", "Pays invoices 1006 and 1009 in full");
  await expect(sheet.getByRole("checkbox", { checked: true })).toHaveCount(2);
  await expect(sheet.getByRole("table")).toContainText("3,475.44");
  await sheet.getByRole("checkbox", { name: /Invoice 1009/ }).uncheck();
  await expect(sheet.getByText("1,088.64 is left to match.")).toBeVisible();
  await expect(match(page)).toBeDisabled();
  await sheet.getByRole("checkbox", { name: /Invoice 1009/ }).check();
  await match(page).click();
  await expect(row(page, "PARALLEL")).toHaveCount(0);
  await page.keyboard.press("z");
  await expect(page.getByText("Match undone. 3,475.44 is waiting again.")).toBeVisible();
  await expect(row(page, "PARALLEL", "Pays invoices 1006 and 1009 in full")).toHaveCount(1);
});

test("a short card payment is a fee only once it is accepted", async ({ page }) => {
  await visit(page, "/bank");
  const sheet = await openRow(page, "HALCYON", "less a fee of 14.10");
  await sheet.getByText("Accept 14.10 as a fee").click();
  await expect(match(page)).toBeDisabled();
  await sheet.getByText("Accept 14.10 as a fee").click();
  await expect(sheet.getByRole("table")).toContainText("Merchant");
  await match(page).click();
  await expect(row(page, "HALCYON")).toHaveCount(0);
});

test("a matched payment leads to its bank line, where the match is undone", async ({ page }) => {
  await page.goto("/invoices?invoice=inv-oakline-2026-12-15");
  await expect(drawer(page).getByText("Invoice 1008", { exact: true })).toBeVisible();
  await expect(drawer(page).getByRole("button", { name: "Take back" })).toHaveCount(0);
  await drawer(page).getByRole("link", { name: "In the bank" }).click();
  await expect(drawer(page).getByText("Matched by")).toBeVisible();
  await expect(drawer(page)).toContainText("Bank agent");
  await drawer(page).getByRole("button", { name: "Undo match" }).click();
  await expect(match(page)).toBeEnabled();
  await expect(drawer(page)).toContainText("The exact amount expected from Oakline Grocers, invoice 1008");
});

test("a match that could not be saved comes back", async ({ page }) => {
  await visit(page, "/bank");
  await setOutage(page, true);
  await openRow(page, "SERVICE FEE");
  await match(page).click();
  await expect(page.getByText("That was not saved. The ledger could not be reached.")).toBeVisible();
  await expect(row(page, "SERVICE FEE")).toHaveCount(1);
});

test("money on the way and matched lines have their own lists", async ({ page }) => {
  await visit(page, "/bank");
  await show(page, "On the way");
  await expect(row(page, "Halcyon Offices")).toHaveCount(1);
  await expect(row(page, "-950.00")).toHaveCount(1);
  await show(page, "Matched");
  await expect(row(page, "CARD PROCESSOR PAYOUT")).not.toHaveCount(0);
  await page.keyboard.press("ControlOrMeta+k");
  await page.keyboard.type("transfer ref");
  await page.keyboard.press("Enter");
  await expect(drawer(page)).toContainText("TRANSFER REF 88213");
});

test("sample settings are within reach on a phone", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 800 });
  await visit(page, "/bank");
  await page.getByRole("button", { name: /Sample data/ }).click();
  await expect(page.getByText("Simulate an outage")).toBeVisible();
});
