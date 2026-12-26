import { readFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { enterOffice, finalizeInvoice } from "./office";
import { ON_SERVER, drawer, enterSample, expectAccessible, savedBooks } from "./support";

const amountIn = (text: string): number => Number(text.replaceAll(/[^\d.]/g, "")) * (/[-−(]/.test(text) ? -1 : 1);

test("a customer's statement adds up, and is a page, a file and a paper", async ({ page }) => {
  await enterSample(page);
  await page.goto("/customers/parallel");
  await page.getByRole("link", { name: "Statement" }).click();
  await expect(page).toHaveURL(/\/customers\/parallel\/statement$/);
  await page.getByRole("button", { name: "Back to November 2026" }).click();
  await expect(page).toHaveURL(/\/customers\/parallel\/statement\?period=2026-11$/);
  await page.goto("/customers/parallel/statement?period=2026-Q4");
  const table = page.getByRole("table");
  await expect(table.getByRole("rowheader", { name: "Owed after" })).toBeVisible();
  const rows = await table.locator("tbody tr").evaluateAll((all) => all.map((row) => [...row.querySelectorAll("td:not(:first-child)")].map((cell) => cell.textContent ?? "")));
  expect(rows.length).toBeGreaterThan(4);
  const changes = rows.slice(1, -1).reduce((sum, [change = ""]) => sum + amountIn(change), 0);
  const [before, after] = [rows.at(0), rows.at(-1)].map((row) => amountIn(row?.at(-1) ?? ""));
  expect((before ?? 0) + changes).toBeCloseTo(after ?? NaN, 2);

  const [file] = await Promise.all([page.waitForEvent("download"), page.getByRole("button", { name: "Download as a spreadsheet" }).click()]);
  expect(file.suggestedFilename()).toBe("statement-2026-10-01-2026-12-24.csv");
  expect(await readFile(await file.path(), "utf8")).toContain(`"Owed after","","","${(after ?? NaN).toFixed(2)}"`);
  if (ON_SERVER) {
    const [pdf] = await Promise.all([page.waitForEvent("download"), page.getByRole("button", { name: "Download PDF" }).click()]);
    expect(pdf.suggestedFilename()).toBe("statement-2026-10-01-2026-12-24.pdf");
  }

  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(drawer(page).getByText(ON_SERVER ? "A sample company sends no mail." : "Sending needs the server.")).toBeVisible();
  await expectAccessible(page);
  await drawer(page).getByRole("button", { name: "Back" }).click();
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await expectAccessible(page);
  }
  await page.setViewportSize({ width: 390, height: 800 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
  await page.emulateMedia({ media: "print" });
  await expect(page.getByRole("button")).toHaveCount(0);
  await expect(table).toBeVisible();
  await page.emulateMedia({ media: "screen" });

  await page.goto("/customers/parallel/statement?period=2027-01");
  await expect(page.getByText("These days are still to come.")).toBeVisible();
  await page.goto("/customers/parallel/statement?period=2025-01-01_2026-12-24");
  await expect(page.getByText("A statement is for a year at most.")).toBeVisible();
});

test("a statement goes out by mail when somebody sends it", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await finalizeInvoice(page);
  const customer = (await savedBooks(page))?.customers[0]?.id ?? "";
  await page.goto(`/customers/${customer}/statement`);
  await expect(page.getByRole("link", { name: "Invoice 1001" })).toBeVisible();
  await expect(page.getByText("Statements sent")).toHaveCount(0);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(drawer(page).getByLabel("To", { exact: true })).toHaveValue("pay@harbor.example");
  await expectAccessible(page);
  await drawer(page).getByRole("button", { name: "Send statement" }).click();
  await expect(page.getByText("The statement is on its way to pay@harbor.example")).toBeVisible();
  await expect(page.getByRole("main").getByText(/^Sent, .* by Ada Marsh/)).toBeVisible({ timeout: 15_000 });
});
