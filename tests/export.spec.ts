import { readFile } from "node:fs/promises";
import { type Page, expect, test } from "@playwright/test";
import { enterOffice, finalizeInvoice } from "./office";
import { ON_SERVER, enterSample, expectAccessible } from "./support";

const card = (page: Page, service: string) => page.getByRole("listitem").filter({ has: page.getByRole("heading", { level: 3, name: service }) });

async function expectAccessibleInBothThemes(page: Page): Promise<void> {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await expectAccessible(page);
  }
}

/** The worker takes a moment. */
const SOON = { timeout: 20_000 };

async function connectAt(page: Page, service: "QuickBooks" | "Xero"): Promise<string> {
  await page.goto("/settings/connections");
  await card(page, service).getByRole("button", { name: `Connect ${service}` }).click();
  const code = new URL((await page.getByRole("link", { name: "Allow" }).getAttribute("href")) ?? "").searchParams.get("code") ?? "";
  await page.getByRole("link", { name: "Allow" }).click();
  return code;
}

async function createMissing(page: Page, count: number, service: string): Promise<void> {
  await page.getByRole("button", { name: "Create missing accounts" }).click();
  const list = page.getByRole("region", { name: "Accounts to create" });
  await expect(list.getByRole("listitem")).toHaveCount(count);
  await list.getByRole("button", { name: `Create ${count} accounts in ${service}` }).click();
  await expect(page.getByText(`The accounts are in ${service} now`)).toBeVisible(SOON);
}

test("the journal is downloaded as a file, also without a connection", async ({ page }) => {
  await enterSample(page);
  await page.goto("/reports");
  await page.getByRole("link", { name: "Accounting export" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Accounting export" })).toBeVisible();
  await expect(page.getByLabel("From")).toBeVisible();
  await expectAccessibleInBothThemes(page);
  const [download] = await Promise.all([page.waitForEvent("download"), page.getByRole("button", { name: "Download CSV" }).click()]);
  expect(download.suggestedFilename()).toMatch(/^journal-2\d{3}-\d\d-01_2\d{3}-\d\d-\d\d\.csv$/);
  const [head, first] = (await readFile(await download.path(), "utf8")).split("\r\n");
  expect(head).toBe('\uFEFF"Date","Entry","Account number","Account","Debit","Credit","Description","Takes back entry"');
  expect(first).toMatch(/^"2\d{3}-\d\d-\d\d","\d+","\d{4}",/);
  await page.getByLabel("From").fill("2020-01-01");
  await expect(page.getByText("Choose a year at most.")).toBeVisible();
  await expect(page.getByRole("button", { name: "Download CSV" })).toBeDisabled();
});

test("entries go to QuickBooks, and one it refuses waits for somebody", async ({ page }) => {
  test.skip(!ON_SERVER);
  // The worker takes its time, more than once.
  test.slow();
  await enterOffice(page);
  await finalizeInvoice(page);
  await page.goto("/export");
  await page.getByRole("link", { name: "Connect accounting software" }).click();
  const company = await connectAt(page, "QuickBooks");

  await expect(page).toHaveURL(/\/export$/);
  await expect(page.getByText("QuickBooks is connected to Marsh Coffee LLC.")).toBeVisible();
  // What seems the same is chosen already, and what cannot be used says why.
  await expect(page.getByLabel(/^Cash/)).toHaveValue("35");
  await expect(page.getByLabel(/^Sales Revenue/)).toHaveValue("79");
  await expect(page.getByLabel(/^Accounts Receivable/).getByRole("option", { name: "Accounts Receivable (A/R): Its lines need a customer in QuickBooks" })).toBeDisabled();
  await expect(page.getByRole("button", { name: "Start export" })).toBeDisabled();
  await expectAccessibleInBothThemes(page);
  await createMissing(page, 27, "QuickBooks");
  await expect(page.getByLabel(/^Accounts Receivable/)).toHaveValue(/^new-/);

  await page.request.get(`http://127.0.0.1:4182/close?company=${company}&closed=yes`);
  await page.getByRole("button", { name: "Start export" }).press("Enter");
  await expect(page.getByText("Entries are going to QuickBooks")).toBeVisible();
  await expect(page.getByText(/The account period has closed/)).toBeVisible(SOON);
  await expect(page.getByText("0 entries are in QuickBooks, 1 not")).toBeVisible();
  await expectAccessibleInBothThemes(page);
  await page.goto("/overview");
  await page.getByRole("link", { name: /QuickBooks refused 1 entry/ }).click();

  await page.request.get(`http://127.0.0.1:4182/close?company=${company}&closed=no`);
  await page.getByRole("button", { name: "Try again with entry 1" }).click();
  await expect(page.getByText("The one entry is in QuickBooks")).toBeVisible(SOON);

  await page.getByRole("button", { name: "Change accounts" }).click();
  await page.getByLabel(/^Rent/).selectOption({ label: "Freight (Northstar)" });
  await page.getByRole("button", { name: "Save accounts" }).click();
  await expect(page.getByText("Entries go to these accounts from now on")).toBeVisible();
  await expect(page.getByRole("button", { name: "Change accounts" })).toBeVisible();

  await page.goto("/settings/connections");
  await expect(card(page, "Xero")).toHaveCount(0);
  await card(page, "QuickBooks").getByRole("button", { name: "Disconnect QuickBooks" }).click();
  await expect(card(page, "QuickBooks")).toContainText("the export goes on where it stopped");
  await card(page, "QuickBooks").getByRole("button", { name: "Disconnect QuickBooks" }).last().click();
  await expect(card(page, "Xero")).toHaveCount(1);
});

test("Xero asks for which company these books are", async ({ page }) => {
  test.skip(!ON_SERVER);
  // The worker takes its time, more than once.
  test.slow();
  await enterOffice(page);
  await finalizeInvoice(page);
  await connectAt(page, "Xero");
  await expect(page).toHaveURL(/\/settings\/connections#accounting$/);
  await card(page, "Xero").getByLabel("Which company are these books for?").selectOption("Marsh Bakery");
  await expectAccessibleInBothThemes(page);
  await card(page, "Xero").getByRole("button", { name: "Use this company" }).click();
  await card(page, "Xero").getByRole("link", { name: "See the accounting export" }).click();
  await expect(page.getByText("Xero is connected to Marsh Bakery.")).toBeVisible();
  await createMissing(page, 28, "Xero");
  await page.getByRole("button", { name: "Start export" }).click();
  await expect(page.getByText("The one entry is in Xero")).toBeVisible(SOON);
});

test("NetSuite is connected in steps, with a certificate from here", async ({ page }) => {
  test.skip(!ON_SERVER);
  // The worker takes its time, more than once.
  test.slow();
  await enterOffice(page);
  await finalizeInvoice(page);
  await page.goto("/settings/connections");
  const netsuite = card(page, "NetSuite");
  await netsuite.getByRole("button", { name: "Connect NetSuite" }).click();
  const [download] = await Promise.all([page.waitForEvent("download"), netsuite.getByRole("button", { name: "Download certificate" }).click()]);
  expect(await readFile(await download.path(), "utf8")).toMatch(/^-----BEGIN CERTIFICATE-----\n[\s\S]+-----END CERTIFICATE-----\n$/);
  await expectAccessibleInBothThemes(page);
  await netsuite.getByLabel("Client ID").fill("wrong");
  await netsuite.getByLabel("Certificate ID").fill("cert-1");
  await netsuite.getByLabel("SuiteTalk address").fill("https://1234567.suitetalk.api.netsuite.com");
  await netsuite.getByRole("button", { name: "Connect NetSuite" }).click();
  await expect(netsuite.getByRole("alert").last()).toContainText("NetSuite does not accept the certificate");
  await netsuite.getByLabel("Client ID").fill(`good-${crypto.randomUUID()}`);
  await netsuite.getByRole("button", { name: "Connect NetSuite" }).click();
  await netsuite.getByRole("link", { name: "See the accounting export" }).click();
  // It has them all, and Northstar makes none there.
  await expect(page.getByLabel(/^Bank Fees/)).not.toHaveValue("");
  await expect(page.getByRole("button", { name: "Create missing accounts" })).toHaveCount(0);
  await expect(page.getByText("If NetSuite asks for journals to be approved")).toBeVisible();
  await page.getByRole("button", { name: "Start export" }).click();
  await expect(page.getByText("The one entry is in NetSuite")).toBeVisible(SOON);
});
