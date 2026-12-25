import { readFile } from "node:fs/promises";
import { type Page, expect, test } from "@playwright/test";
import { codeFor } from "./authenticator";
import { enterOffice } from "./office";
import { ON_SERVER, drawer, expectAccessible, openRow } from "./support";

const PASSWORD = "a long enough password";
/** Checking a password is slow on purpose. */
const HASHING = { timeout: 15_000 };

const now = new Date();
const firstDay = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1)).toISOString().slice(0, 10);
const dayBefore = new Date(Date.parse(firstDay) - 86_400_000).toISOString().slice(0, 10);

/** The quickest way to a bill: one that was open when the books began. */
async function bringBill(page: Page): Promise<void> {
  await page.goto("/opening");
  await page.getByLabel("First month").selectOption(firstDay);
  await page.getByLabel("Bank balance").fill("700.00");
  await page.getByRole("button", { name: "Add a bill" }).click();
  const bill = page.getByRole("group", { name: "Bill 1" });
  await bill.getByLabel("Vendor").fill("Pine Supply");
  await bill.getByLabel("Number").fill("77");
  await bill.getByLabel("Date").fill(dayBefore);
  await bill.getByLabel("Due").fill(dayBefore);
  await bill.getByLabel("Still owed").fill("700.00");
  await page.getByRole("button", { name: "Post opening balances" }).click();
  await expect(page.getByText("These books begin on")).toBeVisible();
}

async function useAuthenticator(page: Page): Promise<string> {
  await page.goto("/settings");
  await page.getByRole("button", { name: "Turn on" }).click();
  const secret = ((await page.getByText(/^([A-Z2-7]{4} ){7}[A-Z2-7]{4}$/).textContent()) ?? "").replaceAll(" ", "");
  await page.getByLabel("Code the app shows now").fill(codeFor(secret));
  await page.getByLabel("Your password now").fill(PASSWORD);
  await page.getByRole("button", { name: "Turn on" }).click();
  await expect(page.getByText(/Keep these somewhere safe/)).toBeVisible(HASHING);
  await page.getByRole("button", { name: "I have saved them" }).click();
  return secret;
}

test("a company sets up its bank file and releases a payment with a code", async ({ page }) => {
  test.skip(!ON_SERVER, "The browser keeps no account numbers.");
  test.setTimeout(120_000);
  await enterOffice(page);
  await bringBill(page);

  await page.goto("/bills");
  const sheet = await openRow(page, "Pine Supply", "77");
  await sheet.getByRole("button", { name: "Enter bank details" }).click();
  await sheet.getByLabel("Routing number").fill("011401533");
  await sheet.getByLabel("Account number").fill("9988770042");
  await sheet.getByRole("button", { name: "Save bank details" }).click();
  // Nobody else may approve here, so whoever entered it calls the vendor.
  await sheet.getByRole("button", { name: "Confirm bank details" }).click();
  await sheet.getByLabel(/^Account number/).fill("9988770042");
  await sheet.getByRole("button", { name: "Confirm", exact: true }).click();
  await expect(sheet.getByText(/^Confirmed by/)).toBeVisible();

  await page.goto("/settings");
  await page.getByRole("button", { name: "Set up the bank file" }).click();
  await page.getByLabel("Name of your bank").fill("First Bank");
  await page.getByLabel("Routing number of your bank").fill("021000012");
  await page.getByLabel("Immediate origin").fill("12-3456789");
  await page.getByText("The file also debits our account").click();
  await page.getByRole("button", { name: "Save bank file" }).click();
  await expect(page.getByText("This is not the routing number of a bank")).toBeVisible();
  await expect(page.getByText("Up to 10 letters and digits, from your bank")).toBeVisible();
  await expect(page.getByText("An account number has 4 to 17 digits")).toBeVisible();
  await expectAccessible(page);
  await page.getByLabel("Routing number of your bank").fill("021000021");
  await page.getByLabel("Company identification").fill("1234567890");
  await page.getByLabel("Your account number").fill("777000888");
  await page.getByRole("button", { name: "Save bank file" }).click();
  await expect(page.getByText("Debited by the file, ending in 0888")).toBeVisible();
  await expectAccessible(page);

  const secret = await useAuthenticator(page);
  await page.goto("/bills");
  await page.getByRole("button", { name: "Pay bills" }).click();
  const paying = drawer(page);
  await paying.getByRole("checkbox", { name: /Pine Supply/ }).check();
  await paying.getByRole("button", { name: "Prepare payment" }).click();
  await paying.getByLabel(/^Code/).fill("000000");
  await paying.getByRole("button", { name: "Release 700.00" }).click();
  await expect(page.getByText(/This code is not right/)).toBeVisible();
  // The code that turned the app on is used up, and the next one counts already.
  await paying.getByLabel(/^Code/).fill(codeFor(secret, 1));
  await expectAccessible(page);
  await paying.getByRole("button", { name: "Release 700.00" }).click();
  await expect(paying.getByText("Ready for the bank")).toBeVisible();

  const downloading = page.waitForEvent("download");
  await paying.getByRole("button", { name: "Download file" }).click();
  const lines = (await readFile(await (await downloading).path(), "ascii")).split("\r\n").filter((line) => line.startsWith("6"));
  expect(lines.map((line) => [line.slice(1, 3), line.slice(3, 12), line.slice(12, 29).trim(), Number(line.slice(29, 39))])).toEqual([
    ["22", "011401533", "9988770042", 700_00], ["27", "021000021", "777000888", 700_00],
  ]);
  await paying.getByRole("button", { name: "I uploaded it" }).click();
  await expect(paying.getByText("Sent on")).toBeVisible();
});
