import { type Page, expect, test } from "@playwright/test";
import { drawer, enterSample, expectAccessible, savedBooks, visit } from "./support";

const invoiceOf = async (page: Page, number: number) => (await savedBooks(page))?.invoices.find((invoice) => invoice.number === number);

/** Matches the transfer of 640.00 that nothing explains. */
async function keepTransfer(page: Page): Promise<void> {
  await enterSample(page);
  await page.goto("/bank?line=line-40");
  const sheet = drawer(page);
  await sheet.getByText("Invoices", { exact: true }).click();
  await sheet.getByLabel("Keep all of it as a deposit of").selectOption("Oakline Grocers");
  await expect(sheet.getByRole("table")).toContainText("Customer Deposits");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Match" }).click();
  await expect(page.getByText("Matched 640.00")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.deposits.map(({ customerId, amount }) => [customerId, amount])).toEqual([["oakline", 640_00]]);
}

test("money for no invoice is kept as a deposit, and pays part of one later", async ({ page }) => {
  await keepTransfer(page);
  await visit(page, "/customers/oakline");
  await expect(page.getByText("You hold 640.00 of theirs in deposits")).toBeVisible();
  await page.getByText("Deposits", { exact: true }).click();
  await page.getByRole("main").getByRole("button", { name: /^Deposit/ }).click();
  const sheet = drawer(page);
  await expect(sheet).toContainText("You owe them this until it pays an invoice or goes back.");
  await expectAccessible(page);

  await sheet.getByRole("button", { name: /on invoice 1008$/ }).click();
  await sheet.getByLabel("Amount").fill("640.01");
  await expect(sheet.getByText("At most 640.00")).toBeVisible();
  await sheet.getByLabel("Amount").fill("200.00");
  await sheet.getByRole("button", { name: "Use 200.00" }).click();
  await expect(page.getByText("Used 200.00 on invoice 1008")).toBeVisible();
  await expect.poll(async () => (await invoiceOf(page, 1008))?.deposited).toBe(200_00);

  await sheet.getByRole("link", { name: "Invoice 1008", exact: true }).first().click();
  await expect(sheet).toContainText("From deposits");
  await expect(sheet).toContainText("440.00 left");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Take back" }).click();
  await expect.poll(async () => (await invoiceOf(page, 1008))?.deposited).toBeUndefined();
});

test("the rest after an invoice is kept, and a used deposit holds the match", async ({ page }) => {
  await enterSample(page);
  await page.goto("/bank?line=line-41");
  const sheet = drawer(page);
  await expect(sheet.getByLabel(/^Keep/)).toHaveCount(0);
  await sheet.getByRole("checkbox", { name: /Invoice 1009/ }).uncheck();
  await sheet.getByLabel("Keep the other 1,088.64 as a deposit of").selectOption("Parallel Cafe");
  await expect(sheet).toContainText("the payment, then the money at the bank");
  await sheet.getByRole("button", { name: "Match" }).click();
  await expect(page.getByText("Matched 3,475.44")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.deposits.map(({ amount }) => amount)).toEqual([1_088_64]);

  await page.goto("/invoices");
  await page.getByRole("main").getByRole("button").filter({ hasText: "Invoice 1009" }).click();
  await sheet.getByRole("button", { name: /^Use deposit/ }).click();
  // Not all of it: the server sends no invoice that is paid.
  await sheet.getByLabel("Amount").fill("1,000.00");
  await sheet.getByRole("button", { name: "Use 1,000.00" }).click();
  await expect.poll(async () => (await invoiceOf(page, 1009))?.deposited).toBe(1_000_00);

  await page.goto("/bank?line=line-41");
  await sheet.getByRole("button", { name: "Undo match" }).click();
  await expect(page.getByText("This deposit is used on an invoice. Take that back first.")).toBeVisible();
});
