import { type Browser, type Page, expect, test } from "@playwright/test";
import { codeFor } from "./authenticator";
import { linkFor, openOffice } from "./office";
import { ON_SERVER, actAs, drawer, enterSample, expectAccessible, savedBooks } from "./support";

const PASSWORD = "a long enough password";
/** Checking a password is slow on purpose, and takes seconds on a server that was not built for release. */
const HASHING = { timeout: 15_000 };

async function join(page: Page, email: string): Promise<void> {
  await page.goto(linkFor(email));
  await page.getByLabel(/^Password/).fill(PASSWORD);
  await page.getByRole("button", { name: "Join" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Queue" })).toBeVisible(HASHING);
}

/** Somebody else, in a browser of their own. */
async function other(browser: Browser, email: string): Promise<Page> {
  const page = await browser.newPage();
  await join(page, email);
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
    await page.goto("/settings");
    await page.getByRole("button", { name: "Invite somebody" }).click();
    const email = `tom-${crypto.randomUUID()}@office.example`;
    await page.getByLabel("Name").fill("Tom Lind");
    await page.getByLabel("Email").fill(email);
    await page.getByLabel("Role", { exact: true }).selectOption("Viewer");
    await page.getByRole("button", { name: "Send invitation" }).click();
    await expect(page.getByText(`${email}, has not joined yet`)).toBeVisible();

    const tom = await other(browser, email);
    await expect(tom.getByText("Add a bill")).toHaveCount(0);
    await tom.goto("/invoices");
    await expect(tom.getByRole("heading", { level: 1, name: "Invoices" })).toBeVisible();
    await expect(tom.getByRole("button", { name: "New invoice" })).toHaveCount(0);
    await tom.goto("/settings");
    await expect(tom.getByText("Tom Lind (you)")).toBeVisible();
    await expect(tom.getByRole("button", { name: "Invite somebody" })).toHaveCount(0);

    await page.reload();
    await page.getByLabel("Role of Tom Lind").selectOption("Bookkeeper");
    await expect(page.getByText("Tom Lind is a bookkeeper now")).toBeVisible();
    await tom.goto("/invoices");
    await expect(tom.getByRole("button", { name: "New invoice" })).toBeVisible();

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

  test("codes from an app protect an account, and a recovery code opens it once", async ({ page, browser }) => {
    const office = openOffice();
    await join(page, office.email);
    await page.goto("/settings");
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
    await expect(elsewhere.getByRole("heading", { level: 1, name: "Queue" })).toBeVisible(HASHING);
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
    await expect(elsewhere.getByRole("heading", { level: 1, name: "Queue" })).toBeVisible(HASHING);

    await page.goto("/settings");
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

for (const colorScheme of ["light", "dark"] as const) {
  test(`settings are accessible, ${colorScheme}`, async ({ page }) => {
    await page.emulateMedia({ colorScheme });
    if (ON_SERVER) {
      await join(page, openOffice().email);
      await page.goto("/settings");
      await page.getByRole("button", { name: "Invite somebody" }).click();
      await expect(page.getByLabel("Role of Ada Marsh")).toBeVisible();
    } else {
      await enterSample(page);
      await page.goto("/settings");
    }
    await expect(page.getByLabel("Post without a person up to")).toBeVisible();
    await expectAccessible(page);
  });
}
