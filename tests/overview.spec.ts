import { expect, test } from "@playwright/test";
import { ON_SERVER, actAs, drawer, openRow, savedBooks, visit } from "./support";

const cash = (page: Parameters<typeof visit>[0]) => page.getByRole("slider", { name: "Cash by day" });

test("the overview is the first place in the sidebar, and leads to the work", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("0");
  await expect(page.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible();
  await expect(page.getByRole("navigation", { name: "Main" }).getByRole("link").first()).toHaveAttribute("aria-current", "page");
  await page.getByRole("link", { name: /5 bank lines are not matched/ }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Bank" })).toBeVisible();
});

test("a decision shows on the overview", async ({ page }) => {
  await visit(page, "/overview");
  await expect(page.getByRole("link", { name: /7 bills and credits wait for a decision/ })).toBeVisible();
  const repairs = page.getByRole("row", { name: /Repairs & Maintenance/ });
  await expect(repairs).toHaveCount(0);
  await page.getByRole("link", { name: /^Queue/ }).click();
  await openRow(page, "Meridian");
  await drawer(page).getByRole("button", { name: /^Approve/ }).click();
  await expect(drawer(page)).toHaveCount(0);
  await page.getByRole("link", { name: "Overview" }).click();
  await expect(page.getByRole("link", { name: /6 bills and credits wait for a decision/ })).toBeVisible();
  await expect(repairs).toContainText("1,284.50");
});

test("a chart is read with the arrow keys, or as a table", async ({ page }) => {
  await visit(page, "/overview");
  await cash(page).focus();
  await expect(cash(page)).toHaveAttribute("aria-valuetext", /^December 24, 2026: /);
  await page.keyboard.press("ArrowRight");
  await expect(cash(page)).toHaveAttribute("aria-valuetext", /^December 25, 2026: /);
  await page.keyboard.press("End");
  const last = (await cash(page).getAttribute("aria-valuetext"))?.split(": ")[1] ?? "none";
  await page.getByRole("button", { name: "Show as a table" }).first().click();
  await expect(page.getByRole("columnheader", { name: "Cash after" })).toBeVisible();
  await expect(page.getByRole("row").filter({ hasText: last }).first()).toBeVisible();
});

test("an account leads to its entries", async ({ page }) => {
  await visit(page, "/overview");
  await page.getByRole("link", { name: "Freight", exact: true }).click();
  await expect(page.getByText("Freight balance")).toBeVisible();
});

test("only an owner switches what runs by itself", async ({ page }) => {
  await visit(page, "/overview");
  const reminders = page.getByRole("switch", { name: "Send reminders" });
  await page.getByText("Send reminders", { exact: true }).click();
  await expect(reminders).toBeChecked();
  await expect.poll(async () => (await savedBooks(page))?.policy.sendReminders).toBe(true);
  await actAs(page, "Tom");
  await expect(reminders).toBeDisabled();
  await expect(page.getByText("Only an owner can change these.")).toBeVisible();
});

test("on a phone the overview is in the bar, and closing a month in the menu", async ({ page }) => {
  for (const width of [320, 390]) {
    await page.setViewportSize({ width, height: 800 });
    await visit(page, "/overview");
    const labels = await page.getByRole("navigation", { name: "Main" }).getByRole("link").evaluateAll((links) => links.map((link) => link.querySelector("span")?.getBoundingClientRect()).map((box) => [box?.left ?? 0, box?.right ?? 0] as const));
    expect(labels).toHaveLength(6);
    labels.forEach(([left], index) => expect(left).toBeGreaterThan(labels[index - 1]?.[1] ?? 0));
  }
  await page.getByRole("button", { name: "Search" }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
  await page.keyboard.press("Escape");
  await page.getByRole("button", { name: /Sample data/ }).click();
  await page.getByRole("link", { name: "Close a month" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Close" })).toBeVisible();
});

test("months that did not arrive can be asked for again", async ({ page }) => {
  test.skip(!ON_SERVER, "In the browser they come with the books.");
  await page.route("**/v1/activity", (route) => route.abort());
  await visit(page, "/overview");
  await expect(page.getByText("The months could not be loaded")).toBeVisible();
  await expect(cash(page)).toBeVisible();
  await page.unroute("**/v1/activity");
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(page.getByRole("slider", { name: "Revenue and spending by month" })).toBeVisible();
});
