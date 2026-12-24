import { expect, test } from "@playwright/test";
import { expectAccessible, visit } from "./support";

test("the checklist says what is left in the month, and leads there", async ({ page }) => {
  await visit(page, "/close");
  const main = page.getByRole("main");
  await expect(main.getByRole("heading", { name: "December 2026" })).toBeVisible();
  await expect(main.getByText("The ledger agrees with its documents")).toBeVisible();
  await expect(main.getByRole("link", { name: /1 usual bill has not come Harbor Point Properties/ })).toBeVisible();
  await expect(main.getByRole("button", { name: "Lock December 2026" })).toBeDisabled();
  await expect(main.getByText("December 2026 is not over yet.")).toBeVisible();
  await expect(main.getByText("November 2026")).toBeVisible();
  await expectAccessible(page);
  await main.getByRole("link", { name: /payment has been on the way/ }).click();
  await expect(page).toHaveURL(/\/bank\?show=waiting/);
  await expect(page.getByRole("main").getByText("Bill SB-212")).toBeVisible();
});
