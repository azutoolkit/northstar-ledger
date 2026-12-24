import { type Page, expect, test } from "@playwright/test";
import { drawer, openRow, row, setOutage, visit } from "./support";

const show = (page: Page, filter: string) => page.getByRole("main").getByText(filter, { exact: true }).click();

async function fillNew(page: Page) {
  await page.getByRole("button", { name: "New invoice" }).click();
  const sheet = drawer(page);
  await sheet.getByLabel("Customer").selectOption("Juniper Hotels");
  await sheet.getByLabel("Description").fill("House blend, 5 lb bag");
  await sheet.getByLabel("Quantity").fill("3");
  await sheet.getByLabel("Price each").fill("33.33");
  return sheet;
}

test("a new invoice is written, finalized and found in the ledger", async ({ page }) => {
  await visit(page, "/invoices");
  const sheet = await fillNew(page);
  // 99.99 and 8% tax, rounded to the cent.
  await expect(sheet.getByRole("table")).toContainText("107.99");
  await expect(sheet.getByText("Balanced")).toBeVisible();
  await sheet.getByRole("button", { name: "Finalize" }).click();
  await expect(page.getByText("Invoice 1011 finalized. Juniper Hotels owes 107.99.")).toBeVisible();
  await expect(row(page, "Juniper Hotels", "Invoice 1011")).toHaveCount(1);
  await page.getByRole("link", { name: "Ledger" }).click();
  await expect(row(page, "Juniper Hotels, invoice 1011")).toHaveCount(1);
});

test("an incomplete invoice points at what is missing", async ({ page }) => {
  await visit(page, "/invoices");
  await page.keyboard.press("n");
  const sheet = drawer(page);
  await expect(sheet.getByText("Choose a customer", { exact: true }).and(page.locator("p"))).toHaveCount(0);
  await sheet.getByRole("button", { name: "Finalize" }).click();
  await expect(sheet.getByLabel("Customer")).toBeFocused();
  await expect(sheet.getByText("Say what this is")).toBeVisible();
});

test("what was typed survives closing the drawer, and can be cleared", async ({ page }) => {
  await visit(page, "/invoices");
  await fillNew(page);
  await page.goBack();
  await expect(drawer(page)).toHaveCount(0);
  await page.keyboard.press("n");
  await expect(drawer(page).getByLabel("Description")).toHaveValue("House blend, 5 lb bag");
  await drawer(page).getByRole("button", { name: "Clear" }).click();
  await expect(drawer(page).getByLabel("Description")).toHaveValue("");
});

test("an outage while saving does not lose the invoice", async ({ page }) => {
  await visit(page, "/invoices");
  await setOutage(page, true);
  const sheet = await fillNew(page);
  await sheet.getByRole("button", { name: "Finalize" }).click();
  await expect(page.getByText("That was not saved. The ledger could not be reached.")).toBeVisible();
  await expect(row(page, "Juniper Hotels", "Invoice 1011")).toHaveCount(0);
  // The message before it may still be fading out.
  await expect(page.getByRole("button", { name: "Dismiss" })).toHaveCount(1);
  await page.getByRole("button", { name: "Dismiss" }).click();
  await setOutage(page, false);
  await page.keyboard.press("n");
  await expect(drawer(page).getByLabel("Description")).toHaveValue("House blend, 5 lb bag");
  await drawer(page).getByRole("button", { name: "Finalize" }).click();
  await expect(row(page, "Juniper Hotels", "Invoice 1011")).toHaveCount(1);
  await page.keyboard.press("n");
  await expect(drawer(page).getByLabel("Description")).toHaveValue("");
});

test("an agent's draft is corrected, saved and finalized", async ({ page }) => {
  await visit(page, "/invoices");
  await show(page, "Drafts");
  const sheet = await openRow(page, "Halcyon Offices");
  await expect(sheet).toContainText("Draft by Billing agent");
  await sheet.getByRole("button", { name: "Remove item 2" }).click();
  await sheet.getByRole("button", { name: "Save draft" }).click();
  await expect(page.getByText("Draft for Halcyon Offices saved")).toBeVisible();
  await openRow(page, "Halcyon Offices", "734.40");
  await drawer(page).getByRole("button", { name: "Finalize" }).click();
  await expect(row(page, "Halcyon Offices")).toHaveCount(0);
  await show(page, "Unpaid");
  await expect(row(page, "Halcyon Offices", "734.40")).toHaveCount(1);
});

test("a draft is discarded without a trace in the ledger", async ({ page }) => {
  await visit(page, "/invoices");
  await show(page, "Drafts");
  const sheet = await openRow(page, "Parallel Cafe");
  await sheet.getByRole("button", { name: "Discard" }).click();
  await sheet.getByRole("button", { name: "Discard draft" }).click();
  await expect(row(page, "Parallel Cafe")).toHaveCount(0);
  await show(page, "All");
  await expect(row(page, "Parallel Cafe", "Draft")).toHaveCount(0);
});

test("a payment in parts closes the invoice, and can be undone", async ({ page }) => {
  await visit(page, "/invoices");
  const sheet = await openRow(page, "Bluebird Market");
  await expect(sheet).toContainText("20 days late");
  await page.keyboard.press("p");
  await sheet.getByLabel("Amount").fill("9,999.00");
  await expect(sheet.getByText("Only 2,125.44 is owed")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Record payment" })).toBeDisabled();
  await sheet.getByLabel("Amount").fill("125.44");
  await expect(sheet.getByRole("table", { name: "Journal entry this will post" })).toContainText("AR Clearing");
  await page.keyboard.press("Enter");
  await expect(page.getByText("Recorded 125.44 from Bluebird Market")).toBeVisible();
  await expect(sheet.getByText("2,000.00").first()).toBeVisible();
  await page.keyboard.press("p");
  await page.keyboard.press("Enter");
  await expect(sheet.getByText("Paid", { exact: true }).first()).toBeVisible();
  await expect(sheet.getByRole("button", { name: /Record payment|Credit/ })).toHaveCount(0);
  await page.keyboard.press("z");
  await expect(page.getByText(/Payment taken back/)).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Record payment" })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Take back" })).toHaveCount(1);
});

test("a credit needs a reason and returns tax with it", async ({ page }) => {
  await visit(page, "/invoices");
  const sheet = await openRow(page, "Parallel Cafe", "Invoice 1006");
  await page.keyboard.press("c");
  await sheet.getByLabel("Amount").fill("108.00");
  await expect(sheet.getByRole("button", { name: "Post credit note" })).toBeDisabled();
  await sheet.getByLabel("Why credit it?").fill("Torn bags");
  const entry = sheet.getByRole("table", { name: "Journal entry this will post" });
  await expect(entry.getByRole("row", { name: /Sales Returns/ })).toContainText("100.00");
  await expect(entry.getByRole("row", { name: /Sales Tax/ })).toContainText("8.00");
  await page.keyboard.press("Enter");
  await expect(page.getByText("Credited 108.00 to Parallel Cafe")).toBeVisible();
  await expect(sheet).toContainText("Torn bags");
  await expect(sheet.getByRole("button", { name: "Void" })).toHaveCount(0);
});

test("voiding and writing off ask first", async ({ page }) => {
  await visit(page, "/invoices");
  let sheet = await openRow(page, "Juniper Hotels");
  await expect(sheet.getByRole("button", { name: "Write off" })).toHaveCount(0);
  await sheet.getByRole("button", { name: "Void" }).click();
  await sheet.getByRole("button", { name: "Void invoice" }).click();
  await expect(page.getByText(/Invoice \d+ voided/)).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(row(page, "Juniper Hotels")).toHaveCount(0);
  sheet = await openRow(page, "Bluebird Market");
  await sheet.getByRole("button", { name: "Write off" }).click();
  await sheet.getByRole("button", { name: "Write off" }).click();
  await expect(sheet.getByText("Written off", { exact: true })).toBeVisible();
});

test("the palette finds an invoice by number", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("ControlOrMeta+k");
  await page.keyboard.type("invoice 1006");
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/invoices\?invoice=/);
  await expect(drawer(page)).toContainText("Invoice 1006");
});
