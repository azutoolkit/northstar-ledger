import { type Page, expect, test } from "@playwright/test";
import { enterOffice } from "./office";
import { ON_SERVER, enterSample, expectAccessible } from "./support";

const card = (page: Page, service: string) => page.getByRole("listitem").filter({ has: page.getByRole("heading", { level: 3, name: service }) });

async function expectAccessibleInBothThemes(page: Page): Promise<void> {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await expectAccessible(page);
  }
}

test("a sample company says that a real one could connect", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings");
  await expect(page.getByText(ON_SERVER ? "A sample company has nothing to connect." : "Connections need the server.")).toBeVisible();
});

test("Square is connected with one click, and a location", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await page.goto("/settings");
  await card(page, "Square").getByRole("button", { name: "Connect" }).click();
  // Back without having allowed it.
  await page.getByRole("link", { name: "Deny" }).click();
  await expect(page.getByRole("heading", { name: "This is not connected" })).toBeVisible();
  await expect(page).toHaveURL(/\/connect$/);
  await expectAccessibleInBothThemes(page);
  await page.getByRole("link", { name: "Back to settings" }).click();

  await card(page, "Square").getByRole("button", { name: "Connect" }).click();
  await page.getByRole("link", { name: "Allow" }).click();
  await expect(page).toHaveURL(/\/settings#connections$/);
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

test("PayPal is connected with the keys of an app", async ({ page }) => {
  test.skip(!ON_SERVER);
  await enterOffice(page);
  await page.goto("/settings");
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
