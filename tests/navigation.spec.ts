import { type Page, expect, test } from "@playwright/test";
import { drawer, enterSample, expectAccessible, openRow, savedBooks, visit } from "./support";

const heading = (page: Page, name: string) => page.getByRole("heading", { level: 1, name, exact: true });
const main = (page: Page) => page.getByRole("navigation", { name: "Main" });

const PLACES = [
  ["0", "Overview"], ["1", "Queue"], ["2", "Ledger"], ["3", "Bills"], ["4", "Invoices"], ["5", "Bank"], ["6", "Close"],
  ["7", "Reports"], ["8", "Settings"], ["9", "Accounts"], ["v", "Vendors"], ["u", "Customers"],
] as const;

test("every section opens from the sidebar and with its key", async ({ page }) => {
  test.slow();
  await visit(page);
  await expect(main(page).getByRole("link")).toHaveText(["Overview", /^Queue/, "Bills", "Vendors", "Invoices", "Customers", /^Bank/, "Ledger", "Accounts", "Close", "Reports", "Settings"]);
  for (const [, name] of PLACES) {
    const link = main(page).getByRole("link", { name });
    await link.click();
    await expect(link).toHaveAttribute("aria-current", "page");
    await expect(page.getByRole("heading", { level: 1 })).toHaveCount(1);
  }
  for (const [key, name] of PLACES) {
    await page.keyboard.press(key);
    await expect(main(page).getByRole("link", { name })).toHaveAttribute("aria-current", "page");
  }
});

test("the sidebar scrolls in a low window", async ({ page }) => {
  await page.setViewportSize({ width: 1200, height: 420 });
  await visit(page);
  const settings = main(page).getByRole("link", { name: "Settings" });
  await expect(settings).not.toBeInViewport();
  await expect(page.getByRole("button", { name: /Sample data/ })).toBeInViewport({ ratio: 1 });
  await settings.click();
  await expect(heading(page, "Settings")).toBeVisible();
});

test("what the bar on a phone has no room for is in the account menu", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 800 });
  await visit(page);
  await expect(main(page).getByRole("link")).toHaveText([/Overview/, /Queue/, /Ledger/, /Bills/, /Invoices/, /Bank/]);
  for (const name of ["Vendors", "Customers", "Accounts", "Reports", "Settings"]) {
    await page.getByRole("button", { name: /Sample data/ }).click();
    await drawer(page).getByRole("link", { name }).click();
    await expect(heading(page, name)).toBeVisible();
    await expect(drawer(page)).toHaveCount(0);
  }
});

test("a customer is found, changed and billed", async ({ page }) => {
  await enterSample(page);
  await page.goto("/customers");
  await page.getByLabel("Find a customer").fill("nobody at all");
  await expect(page.getByText("No customer is called that.")).toBeVisible();
  await page.getByLabel("Find a customer").fill("JUNI");
  await expect(page.getByRole("main").getByRole("listitem")).toHaveCount(1);
  await page.getByRole("link", { name: /Juniper Hotels/ }).click();
  await expect(heading(page, "Juniper Hotels")).toBeVisible();

  await page.getByRole("button", { name: "Change", exact: true }).click();
  await page.getByLabel("Email, for invoices and reminders").fill("nobody");
  await page.getByLabel("Days to pay").fill("10");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("This is not an email address.")).toBeVisible();
  await expectAccessible(page);
  await page.getByLabel("Email, for invoices and reminders").fill("Pay@Desk.example");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByRole("main").getByText("pay@desk.example")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.customers.find(({ id }) => id === "juniper")).toEqual({ id: "juniper", name: "Juniper Hotels", termsDays: 10, email: "pay@desk.example", address: "Accounts payable\n1200 Harbor Avenue\nPortland, OR 97209" });

  await page.keyboard.press("n");
  await expect(drawer(page).getByLabel("Customer")).toHaveValue("juniper");
  await expect(drawer(page).getByLabel("Due date")).toHaveValue("2027-01-03");
  await drawer(page).getByLabel("Description").fill("Whole bean");
  await drawer(page).getByLabel("Price each").fill("18.50");
  await drawer(page).getByRole("button", { name: "Save draft" }).click();
  await expect(drawer(page)).toHaveCount(0);
  await expect(page.getByRole("main").getByRole("button", { name: /Draft/ }).first()).toBeVisible();

  // What was begun for one customer is not brought to another.
  await page.goto("/customers/bluebird");
  await page.getByRole("button", { name: "New invoice" }).click();
  await expect(drawer(page).getByLabel("Customer")).toHaveValue("bluebird");
});

test("a vendor's page has their bills and credits, and names lead there", async ({ page }) => {
  await enterSample(page);
  await page.goto("/bills?credit=vc-tidewater");
  await drawer(page).getByRole("link", { name: "Tidewater Packaging", exact: true }).click();
  await expect(heading(page, "Tidewater Packaging")).toBeVisible();
  await expect(drawer(page)).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Bank details" })).toBeVisible();

  await openRow(page, "Bill ", "TP-20418");
  await expect(drawer(page)).toContainText("Tidewater Packaging");
  await page.goBack();
  await expect(drawer(page)).toHaveCount(0);
  await expect(heading(page, "Tidewater Packaging")).toBeVisible();

  await page.getByText("Credits", { exact: true }).click();
  await page.getByRole("main").getByRole("button", { name: /^Credit / }).first().click();
  await expect(drawer(page)).toContainText("Credit");
  await page.keyboard.press("Escape");
  await page.getByRole("link", { name: "Vendors", exact: true }).first().click();
  await page.getByLabel("Find a vendor").fill("bright");
  await expect(page.getByRole("main").getByRole("listitem")).toHaveCount(1);

  await page.goto("/invoices?invoice=inv-bluebird-2026-11-20");
  await drawer(page).getByRole("link", { name: "Bluebird Market", exact: true }).click();
  await expect(heading(page, "Bluebird Market")).toBeVisible();
  await page.goto("/vendors/nobody");
  await expect(page.getByText("This vendor does not exist")).toBeVisible();
});
