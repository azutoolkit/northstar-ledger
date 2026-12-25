import { type Page, expect, test } from "@playwright/test";
import { actAs, drawer, enterSample, expectAccessible, savedBooks } from "./support";

const saved = async (page: Page, code: string) => (await savedBooks(page))?.accounts.find((account) => account.code === code);

test("an owner adds an account, and it can be chosen for a bill and an invoice", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings");
  await page.getByRole("link", { name: "See accounts" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Accounts" })).toBeVisible();

  await page.getByRole("button", { name: "Add account" }).click();
  const popup = page.getByRole("dialog", { name: "Add account" });
  await popup.getByLabel("Number").fill("5010");
  await popup.getByLabel("Name").fill("Sampling costs");
  await page.keyboard.press("Enter");
  await expect(popup.getByRole("alert")).toHaveText("5010 is Software already.");
  await popup.getByLabel("Number").fill("65001");
  await expect(popup.getByText(/^An expense, for bills/)).toBeVisible();
  await expectAccessible(page);
  await popup.getByRole("button", { name: "Add account" }).click();
  await expect(page.getByText("Sampling costs is added")).toBeVisible();

  await page.getByRole("button", { name: "Add account" }).click();
  await popup.getByLabel("Number").fill("4030");
  await popup.getByLabel("Name").fill("Repairs for others");
  await page.keyboard.press("Enter");
  await expect(page.getByRole("heading", { name: "Repairs for others" })).toBeVisible();
  await expect.poll(() => saved(page, "4030")).toMatchObject({ name: "Repairs for others" });

  await page.goto("/?proposal=p-northline");
  await expect(drawer(page).getByRole("button", { name: /Edit/ })).toBeVisible();
  await page.keyboard.press("e");
  await expect(drawer(page).getByLabel("Account").first().locator("option", { hasText: "65001 Sampling costs" })).toBeAttached();

  await page.goto("/invoices?invoice=new");
  await drawer(page).getByLabel("Customer").selectOption({ label: "Juniper Hotels" });
  await drawer(page).getByLabel("Description").fill("Grinder repair");
  await drawer(page).getByLabel("Price each").fill("70.00");
  await drawer(page).getByLabel("Account").selectOption({ label: "4030 Repairs for others" });
  const entry = drawer(page).getByRole("table", { name: "Journal entry finalizing will post" });
  await expect(entry.getByRole("row", { name: /Repairs for others/ })).toContainText("70.00");
  await drawer(page).getByRole("button", { name: "Finalize" }).click();
  await expect.poll(async () => (await savedBooks(page))?.journal.some(({ lines }) => lines.some(({ account, credit }) => account === "4030" && credit === 70_00))).toBe(true);

  await page.goto("/settings/accounts");
  await expect(page.getByRole("button", { name: "Remove Sampling costs" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Remove Repairs for others" })).toHaveCount(0);
  await page.getByRole("button", { name: "Remove Sampling costs" }).click();
  await expect(page.getByRole("heading", { name: "Sampling costs" })).toHaveCount(0);
});

test("an account is renamed, retired and brought back, and one Northstar needs is not retired", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings/accounts");
  await page.getByRole("button", { name: "Rename Rent" }).click();
  await page.getByLabel("Name of 5020").fill("Warehouse rent");
  await page.keyboard.press("Enter");
  await expect(page.getByRole("heading", { name: "Warehouse rent" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Retire Cash" })).toHaveCount(0);
  await page.getByRole("button", { name: "Retire Loans" }).click();
  await expect(page.getByText(/Retired, cannot be chosen/)).toBeVisible();
  await expect.poll(() => saved(page, "2500")).toMatchObject({ retired: true });
  await page.goto("/bank?line=line-40");
  await expect(page.getByRole("option", { name: /Loans/ })).toHaveCount(0);
  await page.goto("/settings/accounts");
  await page.getByRole("button", { name: "Bring back Loans" }).click();
  await expect(page.getByRole("button", { name: "Retire Loans" })).toBeVisible();
  await expect.poll(async () => (await saved(page, "2500"))?.retired).toBeUndefined();

  await page.goto("/reports");
  await expect(page.getByText("Warehouse rent").first()).toBeVisible();
  await page.goto("/settings/accounts");
  await actAs(page, "Tom");
  await expect(page.getByText(/^Only an owner can change these/)).toBeVisible();
  await expect(page.getByRole("button", { name: /^(Rename|Retire|Add)/ })).toHaveCount(0);
});
