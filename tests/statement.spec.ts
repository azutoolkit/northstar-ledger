import { type Page, expect, test } from "@playwright/test";
import { expectAccessible, row, savedBooks, visit } from "./support";

const onServer = Boolean(process.env.NORTHSTAR_API_URL);
const upload = (page: Page, text: string) =>
  page.getByLabel("Bank statement").setInputFiles({ name: "december.csv", mimeType: "text/csv", buffer: Buffer.from(`Date,Description,Amount\n${text}`) });

test("importing is not offered when the browser keeps the books", async ({ page }) => {
  test.skip(onServer);
  await visit(page, "/bank");
  await expect(page.getByRole("button", { name: "Import statement" })).toHaveCount(0);
});

test.describe("on the server", () => {
  test.skip(!onServer);

  test("new lines arrive once, and what has one exact answer is matched", async ({ page }) => {
    await visit(page, "/bank");
    await expect(page.getByRole("button", { name: "Import statement" })).toBeVisible();
    const waiting = (await savedBooks(page))?.billPayments.filter((payment) => !payment.bankLineId) ?? [];
    const amounts = waiting.map(({ amount }) => (amount / 100).toFixed(2));
    expect(amounts.length).toBeGreaterThan(0);
    const statement = `12/23/2026,BRIGHT SIGN CO,-81.00\n12/24/2026,CHECK 2201,-${amounts[0]}\n`;
    await upload(page, statement);
    await expect(page.getByText("2 lines added.")).toBeVisible();
    await expect(row(page, "BRIGHT SIGN CO", "Nothing explains this yet")).toHaveCount(1);
    await expect(row(page, "CHECK 2201")).toHaveCount(0, { timeout: 15_000 });
    await page.getByRole("main").getByText("Matched", { exact: true }).click();
    await expect(row(page, "CHECK 2201")).toHaveCount(1);
    await expectAccessible(page);
    await upload(page, statement);
    await expect(page.getByText("All 2 lines are already here.")).toBeVisible();
  });

  test("a statement with a row that cannot be read changes nothing", async ({ page }) => {
    await visit(page, "/bank");
    await upload(page, "12/23/2026,FINE,-1.00\nsoon,BROKEN,-1.00\n");
    await expect(page.getByText("The date in row 3 could not be read.")).toBeVisible();
    await expect(row(page, "FINE")).toHaveCount(0);
  });
});
