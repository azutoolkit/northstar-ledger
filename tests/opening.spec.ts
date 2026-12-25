import { type Page, expect, test } from "@playwright/test";
import { linkFor, openOffice } from "./office";
import { ON_SERVER, drawer, expectAccessible, openRow, savedBooks } from "./support";

/** The first day of last month, and a day before it. */
const now = new Date();
const firstDay = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1)).toISOString().slice(0, 10);
const daysBefore = (days: number): string => new Date(Date.parse(firstDay) - days * 86_400_000).toISOString().slice(0, 10);

async function join(page: Page): Promise<void> {
  await page.goto(linkFor(openOffice().email));
  await page.getByLabel(/^Password/).fill("a long enough password");
  await page.getByRole("button", { name: "Join" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible({ timeout: 15_000 });
}

test("a browser that keeps the books itself offers no opening balances", async ({ page }) => {
  test.skip(ON_SERVER);
  await page.goto("/opening");
  await expect(page.getByText("Opening balances are brought along by an owner")).toBeVisible();
});

test.describe("on the server", () => {
  test.skip(!ON_SERVER, "The browser keeps no accounts.");
  test.slow();

  test("a new company brings its balances, pays an old bill and locks the month", async ({ page }) => {
    await join(page);
    await page.getByRole("link", { name: "Bring opening balances" }).click();
    await page.getByLabel("First month").selectOption(firstDay);
    await page.getByLabel("Bank balance").fill("5,000.00");
    await page.getByLabel("Next invoice number").fill("501");
    await page.getByLabel("List of invoices").setInputFiles({
      name: "open.csv", mimeType: "text/csv",
      buffer: Buffer.from(`Customer,Num,Date,Due Date,Open Balance\nHarbor Inn,A-499,${daysBefore(40)},${daysBefore(10)},"1,200.00"\nMill Cafe,A-500,soon,${daysBefore(5)},300.00\n`),
    });
    await expect(page.getByText("2 invoices read. Check them before you post.")).toBeVisible();

    await page.getByRole("button", { name: "Post opening balances" }).click();
    const second = page.getByRole("group", { name: "Invoice 2" });
    await expect(second.getByText("Enter a date")).toBeVisible();
    await expect(second.getByLabel("Date")).toBeFocused();
    await expectAccessible(page);
    await second.getByLabel("Date").fill(daysBefore(20));

    await page.getByRole("button", { name: "Add a bill" }).click();
    const bill = page.getByRole("group", { name: "Bill 1" });
    await bill.getByLabel("Vendor").fill("Pine Supply");
    await bill.getByLabel("Number").fill("77");
    await bill.getByLabel("Date").fill(daysBefore(30));
    await bill.getByLabel("Due").fill(daysBefore(1));
    await bill.getByLabel("Still owed").fill("700.00");
    await page.getByLabel("Equipment").fill("2,000.00");
    await page.getByLabel("Accumulated Depreciation").fill("500.00");
    await expect(page.getByText("7,300.00 is missing among the credits.")).toBeVisible();
    await page.getByRole("button", { name: "Put it into Owner’s Equity" }).click();
    await expect(page.getByRole("table")).toContainText("Balanced");
    await page.getByRole("button", { name: "Post opening balances" }).click();
    await expect(page.getByText("These books begin on")).toBeVisible();
    await expectAccessible(page);

    // Once more, without typing it again.
    await page.getByRole("button", { name: "Take back opening balances" }).click();
    await page.getByRole("button", { name: "Take back", exact: true }).click();
    await expect(page.getByLabel("Bank balance")).toHaveValue("5,000.00");
    await page.getByRole("button", { name: "Post opening balances" }).click();
    await expect(page.getByText("These books begin on")).toBeVisible();

    await page.getByRole("link", { name: "Bills" }).last().click();
    const sheet = await openRow(page, "Pine Supply", "77");
    await expect(sheet.getByText("In the opening balances")).toBeVisible();
    await sheet.getByRole("button", { name: "Record payment" }).click();
    await sheet.getByRole("button", { name: "Record payment" }).click();
    await expect(page.getByText("Recorded 700.00 to Pine Supply")).toBeVisible();
    await page.keyboard.press("Escape");

    await page.goto("/invoices");
    await openRow(page, "Harbor Inn", "A-499");
    await expect(drawer(page).getByText("Invoice A-499").first()).toBeVisible();
    await expect(drawer(page).getByRole("button", { name: "Void" })).toHaveCount(0);

    await page.goto("/opening");
    await expect(page.getByText("Bill 77 has been paid or credited since.")).toBeVisible();
    await page.goto("/close");
    await page.getByRole("button", { name: /^Lock/ }).first().click();
    await page.getByRole("button", { name: /^Lock/ }).last().click();
    await expect.poll(async () => (await savedBooks(page))?.periods[0]?.status).toBe("LOCKED");
  });

});
