import { expect, test } from "@playwright/test";
import { ON_SERVER, visit } from "./support";

test("a page runs only its own scripts and is shown by nobody else", async ({ page }) => {
  const blocked: string[] = [];
  page.on("console", (message) => {
    if (/Content Security Policy/i.test(message.text())) blocked.push(message.text());
  });
  const [first, second] = [await page.request.get("/bills"), await page.request.get("/bills")];
  const csp = first.headers()["content-security-policy"] ?? "";
  expect(csp).toContain("frame-ancestors 'none'");
  expect(csp).not.toMatch(/script-src[^;]*'unsafe-(inline|eval)'/);
  expect(second.headers()["content-security-policy"]).not.toBe(csp);
  expect(first.headers()).toMatchObject({ "x-content-type-options": "nosniff", "x-frame-options": "DENY", "referrer-policy": "same-origin" });

  await visit(page);
  for (const name of ["Ledger", "Bills", "Invoices", "Bank", "Close"]) await page.getByRole("link", { name: new RegExp(`^${name}`) }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Close" })).toBeVisible();
  // The theme is set by an inline script, before anything shows.
  await expect(page.locator("html")).toHaveAttribute("data-theme", /light|dark/);
  expect(blocked).toEqual([]);

  await page.evaluate(() => {
    const script = document.createElement("div");
    script.innerHTML = `<img src="/none" onerror="document.title='ran'">`;
    document.body.append(script);
  });
  await expect.poll(() => blocked.length).toBeGreaterThan(0);
  expect(await page.title()).not.toBe("ran");
});

test("without anything in front, the interface does not pass requests on", async ({ request }) => {
  test.skip(!ON_SERVER);
  // The door in front answers on 4173, the interface alone on 4174.
  expect((await request.get("http://localhost:4174/v1/door")).status()).toBe(404);
  expect((await request.get("/v1/door")).status()).toBe(200);
});
