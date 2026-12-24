import { type Page, expect, test } from "@playwright/test";
import { connectPayPal, connectSquare, enterOffice, finalizeInvoice } from "./office";
import { ON_SERVER, drawer, expectAccessible, openRow } from "./support";

/** Copies the link of the invoice that is open. */
async function copyLink(page: Page): Promise<string> {
  await page.context().grantPermissions(["clipboard-read", "clipboard-write"]);
  // The test before this one, in the same browser, left its own link there.
  await page.evaluate(() => navigator.clipboard.writeText(""));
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

test("a person says what was given back, and what the shop sold", async ({ page, browser }) => {
  test.skip(!ON_SERVER);
  test.slow();
  await enterOffice(page);
  await connectSquare(page);
  await finalizeInvoice(page);
  const customer = await (await browser.newContext()).newPage();
  await customer.goto(await copyLink(page));
  await customer.getByRole("button", { name: "Pay $18.50 with Square" }).click();
  await customer.getByRole("link", { name: "Pay", exact: true }).click();
  await expect(customer.getByRole("status")).toHaveText("Paid. Thank you");

  // The seller gives a part back at Square, and is paid out. Connecting again makes Northstar ask at once.
  const seller = (await page.context().cookies("http://127.0.0.1:4181")).find(({ name }) => name === "seller")?.value ?? "";
  await page.goto(`http://127.0.0.1:4181/give-back?seller=${seller}`);
  await page.goto("/settings");
  await page.getByRole("button", { name: "Disconnect Square" }).click();
  await page.getByRole("button", { name: "Disconnect Square" }).last().click();
  await expect(page.getByText("Square is disconnected")).toBeVisible();
  await page.getByRole("button", { name: "Connect Square" }).click();
  await page.getByRole("link", { name: "Allow" }).click();
  // The same account comes back to the location it had.
  await expect(page.getByText("Marsh Coffee, Harbor Market")).toBeVisible();

  await expect(async () => {
    await page.goto("/overview");
    await expect(page.getByRole("link", { name: /^1 refund needs an explanation/ })).toBeVisible({ timeout: 2000 });
  }).toPass({ timeout: 30_000 });
  await expect(page.getByRole("link", { name: /^1 other amount at a payment service needs an explanation/ })).toBeVisible();
  await page.getByRole("link", { name: /^1 refund needs an explanation/ }).click();

  await expect(drawer(page).getByRole("heading", { level: 2 })).toHaveText("Square refund, Harbor Inn, invoice 1001");
  await expect(drawer(page)).toContainText("Sales Returns");
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await expectAccessible(page);
  }
  await drawer(page).getByRole("button", { name: "Post" }).click();
  await expect(drawer(page)).toHaveCount(0);
  await expect(page.getByText("Posted 8.50")).toBeVisible();

  await openRow(page, "Square money");
  await expect(drawer(page).getByRole("button", { name: "Post" })).toBeDisabled();
  await drawer(page).getByLabel("Account").selectOption({ label: "4010 Sales Revenue" });
  await drawer(page).getByRole("button", { name: "Post" }).click();
  await expect(drawer(page)).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Needs attention" })).toHaveCount(0);

  await page.getByText("On the way").click();
  await openRow(page, "Square payout");
  await expect(drawer(page)).toContainText("Match it when the bank shows it.");
  await expect(drawer(page)).toContainText("47.86");
  await expectAccessible(page);
  // What was said can be taken back as long as the bank has not shown it.
  await drawer(page).getByRole("link", { name: "Square refund, Harbor Inn, invoice 1001" }).click();
  await drawer(page).getByRole("button", { name: "Take back" }).click();
  await expect(drawer(page).getByRole("button", { name: "Post" })).toBeVisible();
});

test("whoever comes back in another browser is thanked", async ({ page }) => {
  test.skip(!ON_SERVER);
  await page.goto("/i?paid=square");
  await expect(page.getByRole("heading", { name: "Thank you" })).toBeVisible();
  await expectAccessible(page);
});
