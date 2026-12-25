import { expect, test } from "@playwright/test";
import { bringBill, confirmBank, join } from "./office";
import { drawer, expectAccessible } from "./support";

/** The owner of the one company that pays through Plaid. */
const owner = process.env.PLAID_OFFICE;

test("a company pays through Plaid, and calls off what waits for money", async ({ page }) => {
  test.skip(!owner, "Only the company that PLAID_TRANSFER_COMPANY names pays through Plaid.");
  test.setTimeout(90_000);
  await join(page, owner ?? "");
  await bringBill(page);
  await confirmBank(page);

  await page.goto("/payments");
  await expect(page.getByRole("region", { name: "Money at Plaid" })).toContainText("500.00 at Plaid");
  await page.goto("/bills?pay=bills");
  const sheet = drawer(page);
  await sheet.getByRole("checkbox", { name: /Pine Supply/ }).check();
  await expect(sheet.getByText("When this is released, 200.00 moves from your bank to Plaid first.")).toBeVisible();
  await sheet.getByLabel("Amount for bill 77").fill("300.00");
  await expect(sheet.getByText("There is enough money at Plaid, so this leaves within minutes.")).toBeVisible();
  await sheet.getByRole("button", { name: "Prepare payment" }).click();
  await sheet.getByRole("button", { name: "Release 300.00" }).click();
  await expect(sheet.getByText("Sent on")).toBeVisible({ timeout: 20_000 });
  await expect(page.getByText("200.00 at Plaid")).toBeVisible();

  await sheet.getByRole("link", { name: "Bill 77" }).click();
  await sheet.getByRole("link", { name: "Pay", exact: true }).click();
  await expect(sheet.getByText("When this is released, 200.00 moves from your bank to Plaid first.")).toBeVisible();
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Prepare payment" }).click();
  await expect(sheet.getByText("Nobody can take this back once it is sent.")).toBeVisible();
  await sheet.getByRole("button", { name: "Release 400.00" }).click();
  await expect(sheet.getByText("What is open leaves by itself as soon as there is enough money at Plaid.")).toBeVisible();
  await expectAccessible(page);
  await expect(async () => {
    await page.goto("/payments");
    await expect(page.getByRole("region", { name: "Money at Plaid" })).toContainText("200.00 on its way there", { timeout: 1_000 });
  }).toPass({ timeout: 20_000 });
  await expectAccessible(page);

  await page.getByRole("button", { name: /Payment 2/ }).click();
  await sheet.getByRole("button", { name: "Cancel payment" }).click();
  await expect(sheet.getByText(/Money that moved to Plaid stays there/)).toBeVisible();
  await sheet.getByRole("button", { name: "Cancel this payment" }).click();
  await expect(sheet.getByText("Cancelled", { exact: true })).toBeVisible();
});
