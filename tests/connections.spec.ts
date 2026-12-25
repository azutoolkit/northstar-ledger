import { type Page, expect, test } from "@playwright/test";
import { enterOffice } from "./office";
import { ON_SERVER, drawer, enterSample, expectAccessible, openRow, row } from "./support";

const card = (page: Page, service: string) => page.getByRole("listitem").filter({ has: page.getByRole("heading", { level: 3, name: service }) });

async function expectAccessibleInBothThemes(page: Page): Promise<void> {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await expectAccessible(page);
  }
}

test("a sample company says that a real one could connect", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings/connections");
  await expect(page.getByText(ON_SERVER ? "A sample company has nothing to connect." : "Connections need the server.")).toBeVisible();
});

test("Square is connected with one click, and a location", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await page.goto("/settings/connections");
  await card(page, "Square").getByRole("button", { name: "Connect" }).click();
  // Back without having allowed it.
  await page.getByRole("link", { name: "Deny" }).click();
  await expect(page.getByRole("heading", { name: "This is not connected" })).toBeVisible();
  await expect(page).toHaveURL(/\/connect$/);
  await expectAccessibleInBothThemes(page);
  await page.getByRole("link", { name: "Back to settings" }).click();

  await card(page, "Square").getByRole("button", { name: "Connect" }).click();
  await page.getByRole("link", { name: "Allow" }).click();
  await expect(page).toHaveURL(/\/settings\/connections#connections$/);
  await expectAccessibleInBothThemes(page);
  await card(page, "Square").getByLabel("Which location are these books for?").selectOption("Harbor Market");
  await card(page, "Square").getByRole("button", { name: "Use this location" }).click();
  await expect(card(page, "Square")).toContainText("Marsh Coffee, Harbor Market");
  await expect(card(page, "Square")).toContainText("Connected by Ada Marsh");

  await card(page, "Square").getByRole("button", { name: "Disconnect Square" }).click();
  await expect(card(page, "Square")).toContainText("What is in the books stays.");
  await card(page, "Square").getByRole("button", { name: "Disconnect Square" }).last().click();
  await expect(card(page, "Square").getByRole("button", { name: "Connect Square", exact: true })).toBeVisible();
});

test("a bank account is connected on the bank's own page, and brings its lines", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await page.goto("/settings/connections");
  await card(page, "Bank account").getByRole("button", { name: "Connect your bank" }).click();
  // Back without having signed in.
  await page.getByRole("link", { name: "Leave" }).click();
  await expect(page.getByText("Nothing was connected, because signing in at the bank was not finished.")).toBeVisible();
  await page.getByRole("link", { name: "Back to settings" }).click();

  await card(page, "Bank account").getByRole("button", { name: "Connect your bank" }).click();
  await page.getByRole("link", { name: "Sign in" }).click();
  await expect(page).toHaveURL(/\/settings\/connections#bank$/);
  const bank = card(page, "Bank account");
  await bank.getByLabel("Which account are these books for?").selectOption("Checking, ending in 0000");
  await expectAccessibleInBothThemes(page);
  await bank.getByLabel("Read lines from").fill(new Date(Date.now() - 9 * 86_400_000).toISOString().slice(0, 10));
  await bank.getByRole("button", { name: "Use this account" }).click();
  await expect(bank).toContainText("First Platypus Bank, Checking, ending in 0000");
  // One at a time.
  await expect(card(page, "Mercury")).toHaveCount(0);
  await bank.getByRole("button", { name: "Update now" }).click();
  await expect(page.getByText(/^Up to date\./)).toBeVisible();

  await page.goto("/bank");
  await expect(page.getByText("so statements are not imported")).toBeVisible();
  await expect(page.getByText(/^Your bank said 112.50 on .*, 100.00 more than its lines here$/)).toBeVisible();
  await expect(row(page, "ACH CREDIT HARBOR INN")).toHaveCount(1);
  await expectAccessibleInBothThemes(page);

  await page.getByRole("link", { name: "your bank" }).click();
  await bank.getByRole("button", { name: "Disconnect your bank" }).click();
  await expect(bank).toContainText("you can import statements again");
  await bank.getByRole("button", { name: "Disconnect your bank" }).last().click();
  await expect(page.getByText("Your bank is disconnected", { exact: true })).toBeVisible();
  await expect(card(page, "Mercury")).toHaveCount(1);
});

test("Mercury is connected with a token, and what it takes back needs attention", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await page.goto("/settings/connections");
  const mercury = card(page, "Mercury");
  await mercury.getByRole("button", { name: "Connect Mercury" }).click();
  await expectAccessibleInBothThemes(page);
  await mercury.getByLabel("Token").fill("wrong");
  await mercury.getByRole("button", { name: "Connect Mercury" }).click();
  await expect(mercury.getByRole("alert")).toHaveText("Mercury does not accept this token. Make a new one there, and connect it again.");
  const token = `good-${crypto.randomUUID()}`;
  await mercury.getByLabel("Token").fill(token);
  await mercury.getByRole("button", { name: "Connect Mercury" }).click();
  await mercury.getByLabel("Read lines from").fill(new Date(Date.now() - 9 * 86_400_000).toISOString().slice(0, 10));
  await mercury.getByRole("button", { name: "Use this account" }).click();
  await expect(mercury).toContainText("Marsh Coffee LLC, Mercury Checking, ending in 2223");
  await mercury.getByRole("button", { name: "Update now" }).click();
  await expect(page.getByText("Up to date", { exact: true })).toBeVisible();

  await page.goto("/bank");
  const line = await openRow(page, "ACH CREDIT HARBOR INN");
  await line.getByText("Other", { exact: true }).click();
  await line.getByLabel("Account").selectOption({ label: "4010 Sales Revenue" });
  await line.getByRole("button", { name: "Match" }).click();
  await expect(row(page, "ACH CREDIT HARBOR INN")).toHaveCount(0);

  await page.request.get(`http://127.0.0.1:4181/take-back?token=${token}`);
  await page.goto("/settings/connections");
  await mercury.getByRole("button", { name: "Update now" }).click();
  await expect(page.getByText("Up to date", { exact: true })).toBeVisible();
  await page.goto("/overview");
  await page.getByRole("link", { name: /The bank took back 18.50/ }).click();
  await expect(drawer(page)).toContainText("Taken back");
});

test("PayPal is connected with the keys of an app", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await page.goto("/settings/connections");
  await card(page, "PayPal").getByRole("button", { name: "Connect" }).click();
  await expectAccessibleInBothThemes(page);
  await card(page, "PayPal").getByLabel("Client ID").fill("an-app");
  await card(page, "PayPal").getByLabel("Secret").fill("wrong");
  await card(page, "PayPal").getByRole("button", { name: "Connect PayPal" }).click();
  await expect(card(page, "PayPal").getByRole("alert")).toHaveText("PayPal does not know this client ID and secret.");
  await card(page, "PayPal").getByLabel("Secret").fill("good");
  await card(page, "PayPal").getByRole("button", { name: "Connect PayPal" }).click();
  await expect(card(page, "PayPal")).toContainText("Account PPMARSH");
  await expect(card(page, "PayPal").getByLabel("Secret")).toHaveCount(0);
});
