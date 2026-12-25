import { type Page, expect, test } from "@playwright/test";
import { billFor, drawer, enterSample, expectAccessible, openRow, row, visit } from "./support";

const rows = (page: Page) => page.getByRole("main").getByRole("button").filter({ hasText: /\d\.\d\d/ });
const toTheEnd = (page: Page) => page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));

test("the ledger goes back to its first entry, a page at a time", async ({ page }) => {
  await visit(page, "/ledger");
  await expect(rows(page).first()).toBeVisible();
  const first = await rows(page).count();
  await expect(async () => {
    await toTheEnd(page);
    await expect(page.getByRole("main")).toContainText("Opening balances", { timeout: 300 });
  }).toPass();
  expect(await rows(page).count()).toBeGreaterThan(first);
  await expect(page.getByRole("button", { name: "Show more" })).toHaveCount(0);
  // Every entry of the sample, each once.
  await expect(rows(page)).toHaveCount(118);
});

test("the button loads more for those who do not scroll", async ({ page }) => {
  // Without the observer nothing loads by itself.
  await page.addInitScript(() => {
    window.IntersectionObserver = class {
      readonly root = null;
      readonly rootMargin = "";
      readonly scrollMargin = "";
      readonly thresholds = [];
      observe(): void {}
      unobserve(): void {}
      disconnect(): void {}
      takeRecords(): IntersectionObserverEntry[] {
        return [];
      }
    };
  });
  await visit(page, "/ledger");
  const more = page.getByRole("button", { name: "Show more" });
  await expect(more).toBeVisible();
  await expectAccessible(page);
  const before = await rows(page).count();
  await more.focus();
  await page.keyboard.press("Enter");
  await expect.poll(() => rows(page).count()).toBeGreaterThan(before);
});

test("a link opens an entry the list has not come to yet", async ({ page }) => {
  await enterSample(page);
  await page.goto("/ledger?entry=je-1");
  await expect(drawer(page)).toContainText("Opening balances");
  await page.goto("/ledger?entry=nothing");
  await expect(drawer(page)).toContainText("This entry does not exist");
});

test("the palette finds an old entry, and Enter waits for the answer", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("ControlOrMeta+k");
  await page.keyboard.type("opening bal");
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/ledger\?entry=je-1$/);
  await expect(drawer(page)).toContainText("Opening balances");
});

test("an approved bill shows at once in the history, once", async ({ page }) => {
  await visit(page);
  const approved = await openRow(page, "Meridian Machine Works");
  await approved.getByRole("button", { name: /^Approve/ }).click();
  await page.getByRole("navigation").getByRole("link", { name: "Ledger" }).click();
  await expect(row(page, "Meridian Machine Works").first()).toBeVisible();
  const count = await row(page, "Meridian Machine Works").count();
  // The screen is ahead of what is saved.
  await expect.poll(() => billFor(page, "p-meridian")).toBe(true);
  await page.reload();
  await expect(row(page, "Meridian Machine Works")).toHaveCount(count);
});
