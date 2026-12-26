import { type Page, expect, test } from "@playwright/test";
import { connectSquare, enterOffice } from "./office";
import { ON_SERVER, drawer, enterSample, expectAccessible, ownClipboard, savedBooks, visit } from "./support";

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

/** Fills in and makes a request, from the customer's page. */
async function askFor(page: Page, amount: string, description: string): Promise<void> {
  await page.getByRole("button", { name: "Ask for a deposit" }).click();
  const sheet = drawer(page);
  await expect(sheet.getByRole("button", { name: "Make request" })).toBeDisabled();
  await expect(sheet).toContainText("Some states tax a deposit when it arrives.");
  await sheet.getByLabel("Amount").fill(amount);
  await sheet.getByLabel("What it is for").fill(description);
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Make request" }).click();
  await expect(sheet.getByRole("button", { name: "Withdraw" })).toBeVisible();
}

test("a deposit is asked for, and the bank line that pays it says so", async ({ page }) => {
  await enterSample(page);
  await page.goto("/customers/oakline");
  await askFor(page, "640.00", "Half ahead for the holiday order");
  const sheet = drawer(page);
  await expect(sheet).toContainText("Deposit request 101");
  await expect.poll(async () => (await savedBooks(page))?.lastRequest).toBe(101);
  await sheet.getByRole("button", { name: /^Send/ }).click();
  await expect(sheet.getByRole("article", { name: "Deposit request 101" })).toContainText("This is not an invoice.");
  await expect(sheet.getByText(ON_SERVER ? "A sample company sends no mail." : "Sending needs the server.")).toBeVisible();
  await expectAccessible(page);

  await page.goto("/bank?line=line-40");
  await sheet.getByText("Invoices", { exact: true }).click();
  await sheet.getByLabel("Keep all of it as a deposit of").selectOption("Oakline Grocers");
  await expect(sheet.getByLabel("Pays", { exact: true }).locator("option:checked")).toHaveText("Deposit request 101, Half ahead for the holiday order");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Match" }).click();
  await expect.poll(async () => (await savedBooks(page))?.depositRequests.map(({ depositId }) => depositId !== undefined)).toEqual([true]);

  await visit(page, "/customers/oakline");
  await page.getByText("Requests", { exact: true }).click();
  await page.getByRole("main").getByRole("button", { name: /^Deposit request 101/ }).click();
  await expect(sheet).toContainText("Paid");
  await expect(sheet.getByRole("button", { name: "Withdraw" })).toHaveCount(0);
  await sheet.getByRole("link", { name: /^Deposit of/ }).click();
  await expect(sheet.getByRole("link", { name: "Deposit request 101" })).toBeVisible();
});

test("a request is withdrawn, after being asked once more", async ({ page }) => {
  await enterSample(page);
  await page.goto("/customers/oakline");
  await askFor(page, "50.00", "Samples");
  await drawer(page).getByRole("button", { name: "Withdraw" }).click();
  await expect(drawer(page)).toContainText("The number stays used.");
  await drawer(page).getByRole("button", { name: "Withdraw request" }).click();
  await expect(page.getByText("Deposit request 101 is withdrawn")).toBeVisible();
  await expect(drawer(page).getByRole("button", { name: /^Send/ })).toHaveCount(0);
  // The server sends no request that is closed.
  await expect.poll(async () => { const books = await savedBooks(page); return [books?.lastRequest, books?.depositRequests.filter(({ withdrawn }) => !withdrawn).length]; }).toEqual([101, 0]);
});

test("a request goes out by mail, and is paid on its page", async ({ page, browser }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await connectSquare(page);
  await page.goto("/invoices?invoice=new");
  const sheet = drawer(page);
  await sheet.getByLabel("Name").fill("Harbor Inn");
  await sheet.getByLabel("Email, for invoices").fill("pay@harbor.example");
  await sheet.getByRole("button", { name: "Add customer" }).click();
  await expect.poll(async () => (await savedBooks(page))?.customers.length).toBe(1);
  await page.goto(`/customers/${(await savedBooks(page))?.customers[0]?.id ?? ""}`);
  await askFor(page, "500.00", "Roaster, half ahead");
  const copied = await ownClipboard(page);
  await sheet.getByRole("button", { name: "Copy link" }).click();
  await expect.poll(copied).toContain("/i#");
  await sheet.getByRole("button", { name: /^Send/ }).click();
  await sheet.getByRole("button", { name: "Send request" }).click();
  await expect(page.getByText("Deposit request 101 is on its way to pay@harbor.example")).toBeVisible();
  await expect(sheet.getByText(/^Sent, .* by Ada Marsh/)).toBeVisible({ timeout: 15_000 });

  const customer = await (await browser.newContext({ viewport: { width: 390, height: 800 } })).newPage();
  await customer.goto(await copied());
  await expect(customer).toHaveTitle("Deposit request 101 from Marsh & Daughters");
  await expect(customer.getByRole("article")).toContainText("This is not an invoice.");
  expect(await customer.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
  await expectAccessible(customer);
  const [file] = await Promise.all([customer.waitForEvent("download"), customer.getByRole("button", { name: "Download PDF" }).click()]);
  expect(file.suggestedFilename()).toBe("deposit-request-101.pdf");
  await customer.getByRole("button", { name: "Pay $500.00 with Square" }).click();
  await customer.getByRole("link", { name: "Pay", exact: true }).click();
  await expect(customer.getByRole("article")).toContainText("Paid. Thank you", { timeout: 15_000 });

  await page.reload();
  await expect(sheet.getByRole("link", { name: /^Deposit of/ })).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.deposits.map(({ amount }) => amount)).toEqual([500_00]);
});
