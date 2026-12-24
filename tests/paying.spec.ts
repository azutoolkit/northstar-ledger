import { type Page, expect, test } from "@playwright/test";
import { connectPayPal, connectSquare, enterOffice, finalizeInvoice } from "./office";
import { ON_SERVER, drawer, expectAccessible } from "./support";

/** Copies the link of the invoice that is open. */
async function copyLink(page: Page): Promise<string> {
  await page.context().grantPermissions(["clipboard-read", "clipboard-write"]);
  await drawer(page).getByRole("button", { name: "Copy link" }).click();
  const copied = () => page.evaluate(() => navigator.clipboard.readText());
  await expect.poll(copied).toContain("/i#");
  return copied();
}

test("a customer pays an invoice with Square, and the books know it", async ({ page, browser }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await connectSquare(page);
  await finalizeInvoice(page);
  const link = await copyLink(page);

  const customer = await (await browser.newContext({ viewport: { width: 390, height: 800 } })).newPage();
  await customer.goto(link);
  const pay = customer.getByRole("button", { name: "Pay $18.50 with Square" });
  await expect(pay).toBeVisible();
  for (const colorScheme of ["light", "dark"] as const) {
    await customer.emulateMedia({ colorScheme });
    await expectAccessible(customer);
  }
  expect(await customer.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
  // Back without paying. The link is still there.
  await pay.click();
  await expect(customer.getByRole("link", { name: "Go back" })).toBeVisible();
  await customer.goBack();
  await pay.click();
  await customer.getByRole("link", { name: "Pay", exact: true }).click();
  await expect(customer.getByRole("status")).toHaveText("Paid. Thank you");
  await expect(customer.getByRole("button", { name: /^Pay/ })).toHaveCount(0);
  await customer.reload();
  await expect(customer.getByRole("article")).toContainText("Paid. Thank you");

  await page.reload();
  await expect(drawer(page)).toContainText("Square");
});

test("a customer chooses how to pay, and PayPal's fee is known at once", async ({ page, browser }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await connectSquare(page);
  await connectPayPal(page);
  await finalizeInvoice(page);
  const customer = await (await browser.newContext()).newPage();
  await customer.goto(await copyLink(page));
  await expect(customer.getByRole("button", { name: "Pay $18.50 with Square" })).toBeVisible();
  await customer.getByRole("button", { name: "Pay $18.50 with PayPal" }).click();
  await customer.getByRole("link", { name: "Pay", exact: true }).click();
  await expect(customer.getByRole("status")).toHaveText("Paid. Thank you");
  await page.reload();
  await expect(drawer(page)).toContainText("Through PayPal");
  await expect(drawer(page)).toContainText("1.14 in fees");
});

test("whoever comes back in another browser is thanked", async ({ page }) => {
  test.skip(!ON_SERVER);
  await page.goto("/i?paid=square");
  await expect(page.getByRole("heading", { name: "Thank you" })).toBeVisible();
  await expectAccessible(page);
});
