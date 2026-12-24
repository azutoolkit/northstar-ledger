import { type Page, expect, test } from "@playwright/test";
import { linkFor, openOffice } from "./office";
import { ON_SERVER, expectAccessible } from "./support";

test.skip(!ON_SERVER, "The browser keeps no accounts.");
test.slow();

const PASSWORD = "a long enough password";

async function signIn(page: Page, email: string, password = PASSWORD): Promise<void> {
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password", { exact: true }).fill(password);
  await page.getByRole("button", { name: "Sign in" }).click();
}

const atHome = (page: Page) => expect(page.getByRole("heading", { level: 1, name: "Queue" })).toBeVisible({ timeout: 15_000 });

test("an owner joins with a link, signs out and comes back to where they were going", async ({ page, browser }) => {
  const office = openOffice();
  const link = linkFor(office.email);
  await page.goto(link);
  await expect(page.getByRole("heading", { name: `Join ${office.name}` })).toBeVisible();
  expect(page.url()).not.toContain("#");
  await page.getByLabel(/^Password/).fill(PASSWORD);
  await page.getByRole("button", { name: "Join" }).click();
  await atHome(page);
  await page.getByRole("button", { name: /Ada Marsh/ }).click();
  await expect(page.getByText("Acting as")).toHaveCount(0);
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByRole("heading", { name: "Sign in" })).toBeVisible();

  await page.goto("/bank?show=all");
  await expect(page).toHaveURL(/\/sign-in\?next=/);
  await signIn(page, office.email, "not the password");
  await expect(page.getByText("The email or the password is not right.")).toBeVisible();
  await signIn(page, office.email);
  await expect(page).toHaveURL("/bank?show=all");

  const stranger = await browser.newPage();
  await stranger.goto(link);
  await expect(stranger.getByRole("heading", { name: "This link no longer works" })).toBeVisible();
});

test("a new password signs everybody out", async ({ page, browser }) => {
  const office = openOffice();
  await page.goto(linkFor(office.email));
  await page.getByLabel(/^Password/).fill(PASSWORD);
  await page.getByRole("button", { name: "Join" }).click();
  await atHome(page);

  const elsewhere = await browser.newPage();
  await elsewhere.goto("/forgot-password");
  await elsewhere.getByLabel("Email").fill(office.email);
  await elsewhere.getByRole("button", { name: "Send the link" }).click();
  await expect(elsewhere.getByRole("heading", { name: "Look in your email" })).toBeVisible();
  await elsewhere.goto(linkFor(office.email));
  await elsewhere.getByLabel(/^Password/).fill("another long password");
  await elsewhere.getByRole("button", { name: "Change password" }).click();
  await atHome(elsewhere);

  await page.reload();
  await expect(page).toHaveURL(/\/sign-in/);
});

test("the sample is one press away and never leads off the site", async ({ page }) => {
  await page.goto("/sign-in?next=https://evil.example/");
  await page.getByRole("button", { name: "Try the sample company" }).click();
  await atHome(page);
  await expect(page).toHaveURL("/");
});

for (const next of ["/.//evil.example/x", "//evil.example", "/\\\\evil.example", "https://evil.example/", "javascript:alert(1)", "http://["]) {
  test(`signing in never leads off the site: ${next}`, async ({ page }) => {
    const elsewhere: string[] = [];
    page.on("request", (request) => {
      if (request.isNavigationRequest() && new URL(request.url()).hostname !== "localhost") elsewhere.push(request.url());
    });
    await page.goto(`/sign-in?next=${encodeURIComponent(next)}`);
    await page.getByRole("button", { name: "Try the sample company" }).click();
    await expect(page.getByRole("button", { name: "Try the sample company" })).toHaveCount(0);
    await page.waitForLoadState();
    expect(elsewhere).toEqual([]);
    expect(new URL(page.url()).hostname).toBe("localhost");
  });
}

test("going back after signing out shows no books", async ({ page }) => {
  const office = openOffice();
  await page.goto(linkFor(office.email));
  await page.getByLabel(/^Password/).fill(PASSWORD);
  await page.getByRole("button", { name: "Join" }).click();
  await atHome(page);
  // What a browser does that kept the page as it was.
  await page.context().clearCookies();
  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true })));
  await expect(page.getByRole("heading", { name: "Sign in" })).toBeVisible();
});

for (const colorScheme of ["light", "dark"] as const) {
  test(`the screens before signing in are accessible, ${colorScheme}`, async ({ page }) => {
    await page.emulateMedia({ colorScheme });
    await page.goto("/sign-in");
    await expect(page.getByRole("button", { name: "Try the sample company" })).toBeVisible();
    await expectAccessible(page);
    await page.goto("/forgot-password");
    await expectAccessible(page);
    await page.goto("/choose-password");
    await expect(page.getByRole("heading", { name: "This link no longer works" })).toBeVisible();
    await expectAccessible(page);
    await page.goto(linkFor(openOffice().email));
    await expect(page.getByRole("button", { name: "Join" })).toBeVisible();
    await expectAccessible(page);
  });
}
