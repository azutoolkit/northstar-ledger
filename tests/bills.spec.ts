import { expect, test } from "@playwright/test";
import { drawer, expectAccessible, openRow, row, savedBooks, visit } from "./support";

const paidOn = async (page: Parameters<typeof savedBooks>[0], number: string) => (await savedBooks(page))?.bills.find((bill) => bill.number === number)?.paid;

test("a payment to a vendor is recorded in two parts and taken back", async ({ page }) => {
  await visit(page, "/bills");
  const number = "LH-57951";
  const sheet = await openRow(page, "Loom Hosting", number);
  await page.keyboard.press("p");
  await expectAccessible(page);
  await sheet.getByLabel("Amount").fill("9,999,999.00");
  await expect(sheet.getByText(/^Only .* is owed$/)).toBeVisible();
  await sheet.getByLabel("Amount").fill("100.00");
  await expect(sheet.getByRole("table")).toContainText("AP Clearing");
  await sheet.getByRole("button", { name: "Record payment" }).click();
  await expect(page.getByText("Recorded 100.00 to Loom Hosting")).toBeVisible();
  await expect.poll(() => paidOn(page, number)).toBe(100_00);

  await page.reload();
  await expect(drawer(page).getByRole("button", { name: "Take back" })).toHaveCount(1);
  await drawer(page).getByRole("button", { name: "Record payment" }).click();
  await drawer(page).getByRole("button", { name: "Record payment" }).click();
  await expect(drawer(page).getByText("Paid", { exact: true }).first()).toBeVisible();
  await page.keyboard.press("z");
  await expect(page.getByText(`Payment taken back. Bill ${number} is owed again.`)).toBeVisible();
  await expect.poll(() => paidOn(page, number)).toBe(100_00);
  await drawer(page).getByRole("button", { name: "Take back" }).click();
  await expect.poll(() => paidOn(page, number)).toBe(0);
});

test("money that left the bank can pay a bill", async ({ page }) => {
  await visit(page, "/bank");
  const sheet = await openRow(page, "SERVICE FEE");
  await sheet.getByText("Bills", { exact: true }).click();
  await sheet.getByRole("checkbox", { name: /Bill LH-57951/ }).check();
  await expect(sheet.getByRole("table")).toContainText("Accounts Payable");
  await sheet.getByRole("button", { name: "Match" }).click();
  await expect(row(page, "SERVICE FEE")).toHaveCount(0);
  await expect.poll(() => paidOn(page, "LH-57951")).toBeGreaterThan(0);
  await page.goto("/bills");
  await openRow(page, "Loom Hosting", "LH-57951");
  await expect(drawer(page).getByRole("button", { name: "Take back" })).toHaveCount(0);
  await drawer(page).getByRole("link", { name: "In the bank" }).click();
  await drawer(page).getByRole("button", { name: "Undo match" }).click();
  await expect.poll(() => paidOn(page, "LH-57951")).toBe(0);
});
