import { type Browser, type Page, expect, test } from "@playwright/test";
import { codeFor } from "./authenticator";
import { linkFor, openOffice } from "./office";
import { ON_SERVER, actAs, drawer, enterSample, expectAccessible, savedBooks } from "./support";

const PASSWORD = "a long enough password";
/** Checking a password is slow on purpose, and takes seconds on a server that was not built for release. */
const HASHING = { timeout: 15_000 };

async function join(page: Page, email: string, startsOn = "Overview"): Promise<void> {
  await page.goto(linkFor(email));
  await page.getByLabel(/^Password/).fill(PASSWORD);
  await page.getByRole("button", { name: "Join" }).click();
  await expect(page.getByRole("heading", { level: 1, name: startsOn })).toBeVisible(HASHING);
}

/** Somebody else, who is no owner, in a browser of their own. */
async function other(browser: Browser, email: string): Promise<Page> {
  const page = await browser.newPage();
  await join(page, email, "Queue");
  return page;
}

test("an owner sets limits, and others only see them", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings");
  const limit = page.getByLabel("Post without a person up to");
  await limit.fill("lots");
  await page.getByRole("button", { name: "Save limits" }).click();
  await expect(page.getByText("Enter an amount like 1,000.00")).toBeVisible();
  await limit.fill("250");
  await page.getByLabel(/Sales tax/).fill("7.25");
  await page.getByRole("button", { name: "Save limits" }).click();
  await expect(page.getByText("Limits saved")).toBeVisible();
  await expect(limit).toHaveValue("250.00");
  await page.getByRole("switch", { name: "Post bills" }).press("Space");
  await expect.poll(async () => (await savedBooks(page))?.policy).toMatchObject({ autoLimit: 250_00, salesTaxBps: 725, autoPost: false, autoMatch: true });

  await actAs(page, "Tom");
  await expect(limit).toBeDisabled();
  await expect(page.getByRole("switch", { name: "Post bills" })).toBeDisabled();
  await expect(page.getByText("Only an owner can change these.")).toBeVisible();
});

test("a new customer is added while writing their invoice", async ({ page }) => {
  await enterSample(page);
  await page.goto("/invoices?invoice=new");
  await drawer(page).getByRole("button", { name: "New customer" }).click();
  await drawer(page).getByLabel("Name").fill("Harbor Inn");
  await drawer(page).getByLabel("Days to pay").fill("14");
  await page.keyboard.press("Enter");
  await expect(drawer(page).getByLabel("Customer").locator("option:checked")).toHaveText("Harbor Inn");
  await expect(drawer(page).getByLabel("Due date")).toHaveValue("2027-01-07");
  await expect.poll(async () => (await savedBooks(page))?.customers.some(({ name }) => name === "Harbor Inn")).toBe(true);
});

test.describe("with accounts", () => {
  test.skip(!ON_SERVER, "The browser keeps no accounts.");
  test.slow();

  test("an owner invites a viewer, who can look and change nothing", async ({ page, browser }) => {
    const office = openOffice();
    await join(page, office.email);
    await page.goto("/settings/people");
    await page.getByRole("button", { name: "Invite somebody" }).click();
    const email = `tom-${crypto.randomUUID()}@office.example`;
    await page.getByLabel("Name", { exact: true }).fill("Tom Lind");
    await page.getByLabel("Email", { exact: true }).fill(email);
    await page.getByLabel("Role", { exact: true }).selectOption("Viewer");
    await page.getByRole("button", { name: "Send invitation" }).click();
    await expect(page.getByText(`${email}, has not joined yet`)).toBeVisible();

    const tom = await other(browser, email);
    await expect(tom.getByText("Add a bill")).toHaveCount(0);
    await tom.goto("/invoices");
    await expect(tom.getByRole("heading", { level: 1, name: "Invoices" })).toBeVisible();
    await expect(tom.getByRole("button", { name: "New invoice" })).toHaveCount(0);
    await expect(tom.getByRole("button", { name: "Upload a contract" })).toHaveCount(0);
    await tom.goto("/customers");
    await expect(tom.getByText("No customers yet")).toBeVisible();
    await tom.goto("/vendors");
    await expect(tom.getByText("No vendors yet")).toBeVisible();
    await tom.goto("/settings/people");
    await expect(tom.getByText("Tom Lind (you)")).toBeVisible();
    await expect(tom.getByRole("button", { name: "Invite somebody" })).toHaveCount(0);

    await page.reload();
    await page.getByLabel("Role of Tom Lind").selectOption("Bookkeeper");
    await expect(page.getByText("Tom Lind is a bookkeeper now")).toBeVisible();
    await tom.goto("/invoices");
    await expect(tom.getByRole("button", { name: "New invoice" })).toBeVisible();
    await expect(tom.getByRole("button", { name: "Upload a contract" })).toBeVisible();

    await page.getByRole("button", { name: "Remove Tom Lind" }).click();
    await page.getByRole("button", { name: "Remove from company" }).click();
    await expect(page.getByText("Tom Lind was removed")).toBeVisible();
    await expect(page.getByLabel("Role of Tom Lind")).toHaveCount(0);
    await tom.reload();
    await expect(tom).toHaveURL(/\/sign-in/);

    await page.getByRole("button", { name: "Remove Ada Marsh" }).click();
    await page.getByRole("button", { name: "Remove from company" }).click();
    await expect(page.getByText("Ada Marsh is the only owner. Make somebody else an owner first.")).toBeVisible();
  });

  test("an owner renames the company, and a viewer only themselves", async ({ page, browser }) => {
    const office = openOffice();
    await join(page, office.email);
    await page.goto("/settings");
    await page.getByLabel(/^Name, also on reminders/).fill("pay.evil.example");
    await page.getByRole("button", { name: "Save name" }).click();
    await expect(page.getByText(/without a link/)).toBeVisible();
    await page.getByLabel(/^Name, also on reminders/).fill("Marsh & Sons");
    await page.getByRole("button", { name: "Save name" }).click();
    await expect(page.getByText("Company name saved")).toBeVisible();
    await expect(page.getByRole("complementary").getByText("Marsh & Sons")).toBeVisible();

    await page.goto("/settings/people");
    await page.getByRole("button", { name: "Invite somebody" }).click();
    const email = `tom-${crypto.randomUUID()}@office.example`;
    await page.getByLabel("Name", { exact: true }).fill("Tom");
    await page.getByLabel("Email", { exact: true }).fill(email);
    await page.getByLabel("Role", { exact: true }).selectOption("Viewer");
    await page.getByRole("button", { name: "Send invitation" }).click();
    await expect(page.getByText(`${email}, has not joined yet`)).toBeVisible();

    const tom = await other(browser, email);
    await tom.goto("/settings");
    await expect(tom.getByLabel(/^Name, also on reminders/)).toBeDisabled();
    await tom.goto("/settings/account");
    await tom.getByRole("button", { name: "Change name" }).click();
    await tom.getByLabel("Your name").fill("ada marsh");
    await tom.getByRole("button", { name: "Save name" }).click();
    await expect(tom.getByText(/is or was called ada marsh/)).toBeVisible();
    await tom.getByLabel("Your name").fill("Tom Lind");
    await tom.getByRole("button", { name: "Save name" }).click();
    await expect(tom.getByRole("complementary").getByText("Tom Lind")).toBeVisible();
    await tom.goto("/settings/people");
    await expect(tom.getByText("Tom Lind (you)")).toBeVisible();
  });

  test("codes from an app protect an account, and a recovery code opens it once", async ({ page, browser }) => {
    const office = openOffice();
    await join(page, office.email);
    await page.goto("/settings/account");
    await page.getByRole("button", { name: "Turn on" }).click();
    await expect(page.getByRole("img", { name: /QR code/ })).toBeVisible();
    await expectAccessible(page);
    const secret = ((await page.getByText(/^([A-Z2-7]{4} ){7}[A-Z2-7]{4}$/).textContent()) ?? "").replaceAll(" ", "");
    await page.getByLabel("Code the app shows now").fill("000000");
    await page.getByLabel("Your password now").fill(PASSWORD);
    await page.getByRole("button", { name: "Turn on" }).click();
    await expect(page.getByText(/This code is not right/)).toBeVisible(HASHING);
    await page.getByLabel("Code the app shows now").fill(codeFor(secret));
    await page.getByRole("button", { name: "Turn on" }).click();
    await expect(page.getByText(/Keep these somewhere safe/)).toBeVisible(HASHING);
    const recovery = (await page.getByRole("listitem").filter({ hasText: /^[a-z2-7]{4}-/ }).first().textContent()) ?? "";
    await page.getByRole("button", { name: "I have saved them" }).click();
    await expect(page.getByText("On. Signing in asks for a code too.")).toBeVisible();

    const elsewhere = await browser.newPage();
    const signIn = async (code: string) => {
      await elsewhere.goto("/sign-in");
      await elsewhere.getByLabel("Email").fill(office.email);
      await elsewhere.getByLabel("Password", { exact: true }).fill(PASSWORD);
      await elsewhere.getByRole("button", { name: "Sign in" }).click();
      await elsewhere.getByLabel(/^Code from your/).fill(code);
      await elsewhere.getByRole("button", { name: "Sign in" }).click();
    };
    await signIn(recovery);
    await expect(elsewhere.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible(HASHING);
    await signIn(recovery);
    await expect(elsewhere.getByText(/it was used already/)).toBeVisible(HASHING);
  });

  test("a new password signs out every other browser", async ({ page, browser }) => {
    const office = openOffice();
    await join(page, office.email);
    const elsewhere = await browser.newPage();
    await elsewhere.goto("/sign-in");
    await elsewhere.getByLabel("Email").fill(office.email);
    await elsewhere.getByLabel("Password", { exact: true }).fill(PASSWORD);
    await elsewhere.getByRole("button", { name: "Sign in" }).click();
    await expect(elsewhere.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible(HASHING);

    await page.goto("/settings/account");
    await page.getByRole("button", { name: "Change password" }).click();
    await page.getByLabel("Your password now").fill(PASSWORD);
    await page.getByLabel(/^New password/).fill("another long password");
    await page.getByRole("button", { name: "Change password" }).click();
    await expect(page.getByText(/Your password is changed/)).toBeVisible(HASHING);
    await page.reload();
    await expect(page.getByRole("heading", { level: 1, name: "Settings" })).toBeVisible();
    await elsewhere.reload();
    await expect(elsewhere).toHaveURL(/\/sign-in/);
  });
});

const TABS = [
  { path: "/settings", tab: "General", shows: "Post without a person up to" },
  { path: "/settings/invoices", tab: "Invoices", shows: "Your address" },
  { path: "/settings/connections", tab: "Connections", shows: "A sample company has nothing to connect|Connections need the server" },
  { path: "/settings/people", tab: "People", shows: "you invite people here" },
  { path: "/settings/account", tab: "Your account", shows: "you change your name and password here" },
] as const;

test("every part of the settings is a tab with an address of its own", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings");
  const tabs = page.getByRole("navigation", { name: "Settings" });
  for (const { path, tab, shows } of TABS) {
    await tabs.getByRole("link", { name: tab }).click();
    await expect(page).toHaveURL(new RegExp(`${path}$`));
    await expect(tabs.getByRole("link", { name: tab })).toHaveAttribute("aria-current", "page");
    await expect(page.getByRole("main").getByText(new RegExp(shows)).first()).toBeVisible();
    await expect(page.getByRole("navigation", { name: "Main" }).getByRole("link", { name: "Settings" })).toHaveAttribute("aria-current", "page");
  }
  await page.goBack();
  await expect(tabs.getByRole("link", { name: "People" })).toHaveAttribute("aria-current", "page");

  await actAs(page, "Tom");
  for (const { tab } of TABS) await expect(tabs.getByRole("link", { name: tab })).toBeVisible();
  await tabs.getByRole("link", { name: "Connections" }).click();
  await expect(page.getByRole("heading", { name: "Connections" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Paying vendors" })).toHaveCount(0);
  await tabs.getByRole("link", { name: "Invoices" }).click();
  await expect(page.getByRole("article", { name: "Invoice 1001" })).toBeVisible();
  await expect(page.getByLabel("Your address")).toHaveCount(0);
});

test("links in mails that were sent before still arrive", async ({ page }) => {
  await enterSample(page);
  for (const part of ["connections", "bank", "accounting"]) {
    await page.goto(`/settings#${part}`);
    await expect(page).toHaveURL(new RegExp(`/settings/connections#${part}$`));
    await page.goto("/overview");
  }
});

test("on a phone the tab on show is in sight", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 700 });
  await enterSample(page);
  await page.goto("/settings/account");
  await expect(page.getByRole("navigation", { name: "Settings" }).getByRole("link", { name: "Your account" })).toBeInViewport({ ratio: 1 });
});

for (const colorScheme of ["light", "dark"] as const) {
  test(`settings are accessible, ${colorScheme}`, async ({ page }) => {
    await page.emulateMedia({ colorScheme });
    if (ON_SERVER) await join(page, openOffice().email);
    for (const { path } of TABS) {
      await page.goto(path);
      await expect(page.getByRole("navigation", { name: "Settings" })).toBeVisible();
      await expect(page.getByRole("status", { name: /^Loading/ })).toHaveCount(0);
      if (ON_SERVER && path.endsWith("people")) await page.getByRole("button", { name: "Invite somebody" }).click();
      if (ON_SERVER && path.endsWith("/account")) await page.getByRole("button", { name: "Change name" }).click();
      await expectAccessible(page);
    }
  });
}
