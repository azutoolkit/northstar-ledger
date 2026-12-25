import { readFile } from "node:fs/promises";
import { type Page, expect, test } from "@playwright/test";
import { expectAccessible, visit } from "./support";

const amount = (page: Page, statement: string, line: string) =>
  page.getByRole("table", { name: statement }).getByRole("row").filter({ has: page.getByRole("rowheader", { name: new RegExp(`^${line}`) }) }).getByRole("cell").first();

test("the three statements agree, and stand beside the month before", async ({ page }) => {
  await visit(page, "/reports?period=2026-12");
  await expect(page.getByRole("table")).toHaveCount(3);
  const text = async (statement: string, line: string) => amount(page, statement, line).innerText();
  expect(await text("Balance sheet", "Total assets")).toBe(await text("Balance sheet", "Total liabilities and equity"));
  expect(await text("Cash flow", "Cash at the end")).toBe(await text("Balance sheet", "Cash"));
  expect(await text("Cash flow", "Net income")).toBe(await text("Income statement", "Net income"));
  await expect(page.getByRole("columnheader", { name: "November 2026" })).toHaveCount(2);
  await expect(page.getByText(/so the real profit is lower/)).toBeVisible();
});

test("the days are chosen, and are in the address", async ({ page }) => {
  await visit(page, "/reports");
  await page.getByRole("button", { name: "Back to November 2026" }).click();
  await expect(page).toHaveURL(/period=2026-11$/);
  await expect(page.getByRole("heading", { name: "November 2026" })).toBeVisible();
  await page.getByText("Quarter", { exact: true }).click();
  await expect(page.getByRole("heading", { name: "October to December 2026" })).toBeVisible();
  await page.getByText("Dates", { exact: true }).click();
  await page.getByLabel("From").fill("2026-12-10");
  await page.getByLabel("To", { exact: true }).fill("2026-12-05");
  await expect(page.getByText("This is before the first day.")).toBeVisible();
  await page.getByLabel("To", { exact: true }).fill("2026-12-20");
  await page.getByRole("button", { name: "Show", exact: true }).click();
  await expect(page).toHaveURL(/period=2026-12-10_2026-12-20$/);
  await expect(page.getByRole("heading", { name: "December 10, 2026 to December 20, 2026" })).toBeVisible();
});

test("a line leads to its entries, and the file holds the same amounts", async ({ page }) => {
  await visit(page, "/reports?period=2026-11");
  const shown = (await amount(page, "Income statement", "Net income").innerText()).replaceAll(",", "");
  const arriving = page.waitForEvent("download");
  await page.getByRole("button", { name: "Download as a spreadsheet" }).click();
  const file = await arriving;
  expect(file.suggestedFilename()).toBe("statements-2026-11.csv");
  expect(await readFile(await file.path(), "utf8")).toContain(`"Income statement","","","Net income","${shown}"`);
  await page.getByRole("link", { name: "Freight", exact: true }).click();
  await expect(page.getByText("Freight balance")).toBeVisible();
});

test("on paper only the statements are left", async ({ page }) => {
  await visit(page, "/reports?period=2026-12");
  await page.emulateMedia({ media: "print" });
  await expect(page.getByRole("navigation", { name: "Main" })).toHaveCount(0);
  await expect(page.getByRole("button")).toHaveCount(0);
  await expect(page.getByRole("table")).toHaveCount(3);
});

test("statements are accessible in both themes, and fit a phone", async ({ page }) => {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await visit(page, "/reports?period=2026-12");
    await expectAccessible(page);
  }
  for (const width of [320, 390]) {
    await page.setViewportSize({ width, height: 800 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
  }
});

test("aging shows who owes what, and leads to the document", async ({ page }) => {
  await visit(page, "/reports");
  await page.getByRole("link", { name: "Aging", exact: true }).click();
  await expect(page).toHaveURL(/\/reports\/aging$/);
  await expect(page.getByRole("navigation", { name: "Main" }).getByRole("link", { name: "Reports" })).toHaveAttribute("aria-current", "page");
  const table = page.getByRole("table");
  const total = async () => table.getByRole("row", { name: /^Total/ }).getByRole("cell").last().innerText();
  await expect(page.getByText(new RegExp(`Accounts Receivable held ${await total()} in the books`))).toBeVisible();

  await page.getByText("You owe", { exact: true }).click();
  await expect(page.getByRole("heading", { name: /^You owe on December 24, 2026/ })).toBeVisible();
  await expect(table.getByRole("columnheader", { name: "Credits" })).toBeVisible();
  await page.getByRole("button", { name: "Tidewater Packaging" }).click();
  await expect(table.getByRole("row", { name: /Credit CR-204/ })).toContainText("-186.50");
  const today = await total();

  await page.getByRole("button", { name: "Month before" }).click();
  await expect(page).toHaveURL(/side=payables&on=2026-11-30$/);
  await expect(page.getByRole("heading", { name: "You owe on November 30, 2026" })).toBeVisible();
  expect(await total()).not.toBe(today);
  await page.getByRole("button", { name: "Today" }).click();
  await expect(page.getByRole("heading", { name: /December 24, 2026/ })).toBeVisible();

  const arriving = page.waitForEvent("download");
  await page.getByRole("button", { name: "Download as a spreadsheet" }).click();
  const file = await arriving;
  expect(file.suggestedFilename()).toBe("payables-2026-12-24.csv");
  expect(await readFile(await file.path(), "utf8")).toContain(`"Total","","","","","","","${today.replaceAll(",", "")}"`);
  await table.getByRole("link", { name: "Credit CR-204" }).click();
  await expect(page.getByRole("dialog")).toContainText("Credit CR-204");
});

test("aging is accessible in both themes, and fits a phone", async ({ page }) => {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await visit(page, "/reports/aging?side=payables");
    await page.getByRole("button", { name: "Tidewater Packaging" }).click();
    await expectAccessible(page);
  }
  for (const width of [320, 390, 768]) {
    await page.setViewportSize({ width, height: 800 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
  }
});
