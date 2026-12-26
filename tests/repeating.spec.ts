import { expect, test } from "@playwright/test";
import { enterOffice } from "./office";
import { ON_SERVER, drawer, enterSample, expectAccessible, savedBooks, visit } from "./support";

test("an invoice is repeated, paused, resumed and stopped", async ({ page }) => {
  await enterSample(page);
  await page.goto("/customers/oakline");
  await page.getByRole("button", { name: "Repeat an invoice" }).click();
  const sheet = drawer(page);
  await expect(sheet.getByLabel("Customer")).toHaveValue("oakline");
  await sheet.getByRole("button", { name: "Save" }).click();
  await expect(sheet.getByLabel("Description")).toBeFocused();

  await sheet.getByLabel("Description").fill("House blend");
  await sheet.getByLabel("Price each").fill("100.00");
  await sheet.getByLabel("First day").fill("2026-12-23");
  await expect(sheet.getByText("This day has passed")).toBeVisible();
  await sheet.getByLabel("First day").fill("2026-12-31");
  // The 31st is the last day of a shorter month, and the 31st again after it.
  await expect(sheet).toContainText(/Dec 31, 2026Jan 31, 2027Feb 28, 2027/);
  await sheet.getByLabel(/^Last day/).fill("2026-12-30");
  await expect(sheet.getByText("This is before the first day")).toBeVisible();
  await sheet.getByLabel(/^Last day/).fill("");
  await sheet.getByRole("switch", { name: "Finalize and mail it without asking" }).check({ force: true });
  await expect(sheet.getByText("This customer has no email address, so nothing can be sent.")).toBeVisible();
  await expectAccessible(page);
  await sheet.getByRole("switch", { name: "Finalize and mail it without asking" }).uncheck({ force: true });
  await sheet.getByRole("button", { name: "Save" }).click();
  await expect(page.getByText("Next invoice for Oakline Grocers on Dec 31, 2026")).toBeVisible();

  await page.getByText("Repeating", { exact: true }).click();
  const row = page.getByRole("main").getByRole("button", { name: /^House blend/ });
  await expect(row).toContainText("Every month, as a draft");
  await page.setViewportSize({ width: 390, height: 800 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
  await expect(page.getByText("Requests", { exact: true })).toBeInViewport({ ratio: 1 });
  await page.setViewportSize({ width: 1280, height: 860 });
  await row.click();
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Pause" }).click();
  await expect(row).toContainText("Paused");
  await row.click();
  await sheet.getByRole("button", { name: "Resume" }).click();
  await expect(row).toContainText("Next on Dec 31, 2026");
  await row.click();
  await sheet.getByRole("button", { name: "Stop", exact: true }).click();
  await expect(sheet).toContainText("The invoices it wrote stay.");
  await sheet.getByRole("button", { name: "Stop it" }).click();
  await expect(row).toHaveCount(0);
});

test("all of them are listed under Invoices", async ({ page }) => {
  await visit(page, "/invoices");
  await page.getByText("Repeating", { exact: true }).click();
  await expect(page.getByRole("main").getByRole("button", { name: /^Parallel Cafe/ })).toContainText("Next on Dec 31, 2026");
  await expectAccessible(page);
  await page.getByRole("button", { name: /^New repeating invoice/ }).click();
  await expect(drawer(page).getByLabel("How often")).toHaveValue("MONTH");
});

test("one goes out by itself, and says where it came from", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  const sheet = drawer(page);
  await page.goto("/invoices?invoice=new");
  await sheet.getByLabel("Name").fill("Harbor Inn");
  await sheet.getByLabel("Email, for invoices").fill("pay@harbor.example");
  await sheet.getByRole("button", { name: "Add customer" }).click();
  await expect.poll(async () => (await savedBooks(page))?.customers.length).toBe(1);

  await page.goto("/invoices?repeating=new");
  await sheet.getByLabel("Customer").selectOption("Harbor Inn");
  await sheet.getByLabel("Description").fill("House blend");
  await sheet.getByLabel("Price each").fill("100.00");
  await sheet.getByRole("switch", { name: "Finalize and mail it without asking" }).check({ force: true });
  await sheet.getByRole("button", { name: "Save" }).click();
  await expect(page.getByText(/^Next invoice for Harbor Inn on/)).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.invoices.map(({ number, state }) => [number, state]), { timeout: 20_000 }).toEqual([[1001, "ISSUED"]]);
  await page.goto("/invoices");
  await page.getByRole("main").getByRole("button").filter({ hasText: "Invoice 1001" }).click();
  await expect(sheet.getByRole("link", { name: "A repeating invoice" })).toBeVisible();
  await expect(sheet.getByText(/^Sent, .* by Ada Marsh/)).toBeVisible({ timeout: 15_000 });
  await expectAccessible(page);
});
