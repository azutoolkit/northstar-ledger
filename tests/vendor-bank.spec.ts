import { expect, test } from "@playwright/test";
import { ON_SERVER, actAs, expectAccessible, openRow, savedBooks, visit } from "./support";

const accountsOf = async (page: Parameters<typeof savedBooks>[0], vendorId: string) => (await savedBooks(page))?.vendorAccounts.filter((account) => account.vendorId === vendorId) ?? [];

test("a bill shows where its vendor is paid", async ({ page }) => {
  await visit(page, "/bills");
  const sheet = await openRow(page, "Cascadia Green Importers");
  await expect(sheet.getByText("Checking, ending in 8810")).toBeVisible();
  await expect(sheet.getByText(/^Confirmed by Elena Ruiz/)).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Change bank details" })).toHaveCount(ON_SERVER ? 1 : 0);
  await expectAccessible(page);
});

test("one person enters bank details and another confirms them", async ({ page }) => {
  test.skip(!ON_SERVER, "Account numbers are kept on the server only");
  await visit(page, "/bills");
  const sheet = await openRow(page, "Quill Office Supply");
  await sheet.getByRole("button", { name: "Enter bank details" }).click();
  await sheet.getByLabel("Routing number").fill("021000022");
  await sheet.getByLabel("Account number").fill("5550 1111");
  await sheet.getByRole("button", { name: "Save bank details" }).click();
  await expect(sheet.getByText("This is not the routing number of a bank")).toBeVisible();
  await expect(sheet.getByText("The approved bills name an account ending in 3725")).toBeVisible();
  await expectAccessible(page);
  await sheet.getByLabel("Routing number").fill("021000021");
  await sheet.getByLabel("Account number").fill("5550 3725");
  await sheet.getByRole("button", { name: "Save bank details" }).click();
  await expect(sheet.getByText("Somebody else has to call Quill Office Supply and confirm it.")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Confirm bank details" })).toHaveCount(0);

  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0);
  await actAs(page, "Tom");
  await openRow(page, "Quill Office Supply");
  await sheet.getByRole("button", { name: "Confirm bank details" }).click();
  await expectAccessible(page);
  await sheet.getByLabel(/^Routing number/).fill("021000021");
  await sheet.getByLabel(/^Account number/).fill("99993725");
  await sheet.getByRole("button", { name: "Confirm", exact: true }).click();
  await expect(page.getByText(/^These are not the numbers that were entered/)).toBeVisible();
  await sheet.getByLabel(/^Account number/).fill("5550-3725");
  await sheet.getByRole("button", { name: "Confirm", exact: true }).click();
  await expect(sheet.getByText(/^Confirmed by Tom Adeyemi/)).toBeVisible();
  expect(await accountsOf(page, "quill")).toMatchObject([{ status: "CONFIRMED", last4: "3725" }]);

  await sheet.getByRole("button", { name: "Remove" }).click();
  await expect(sheet.getByRole("button", { name: "Enter bank details" })).toBeVisible();
  expect(await accountsOf(page, "quill")).toEqual([]);
});
