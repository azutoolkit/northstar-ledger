import { type Page, expect, test } from "@playwright/test";
import { linkFor, openOffice } from "./office";
import { ON_SERVER, actAs, drawer, enterSample, expectAccessible, openRow, savedBooks } from "./support";

const LATE = "/invoices?invoice=inv-bluebird-2026-11-20";

/** A picture of one color, wider than any logo is kept. */
const picture = (page: Page): Promise<Buffer> =>
  page
    .evaluate(() => {
      const canvas = document.createElement("canvas");
      [canvas.width, canvas.height] = [1200, 300];
      const brush = canvas.getContext("2d");
      if (brush) {
        brush.fillStyle = "#0f766e";
        brush.fillRect(0, 0, 1200, 300);
      }
      return canvas.toDataURL("image/png").split(",")[1] ?? "";
    })
    .then((text) => Buffer.from(text, "base64"));

test("an owner chooses how invoices look, and sees it at once", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings");
  const example = page.getByRole("article", { name: "Invoice 1001" });
  await page.getByTitle("Violet").click();
  await page.getByLabel("Your address").fill("1 Quay\nPort Townsend");
  await page.getByLabel("How customers pay you").fill("To account 12 at Harbor Bank");
  await expect(example).toContainText("Port Townsend");
  await expect(example).toContainText("To account 12 at Harbor Bank");
  await expect(example.getByRole("heading", { name: "Invoice 1001" })).toHaveCSS("color", "rgb(109, 40, 217)");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("Invoices are changed")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.letterhead).toMatchObject({ color: "#6d28d9", address: "1 Quay\nPort Townsend" });

  await page.getByLabel("Logo").setInputFiles({ name: "notes.png", mimeType: "image/png", buffer: Buffer.from("not a picture") });
  await expect(page.getByText("This is not a picture that can be used.")).toBeVisible();
  await page.getByLabel("Logo").setInputFiles({ name: "logo.png", mimeType: "image/png", buffer: await picture(page) });
  await expect.poll(() => example.locator("img").evaluate((image: HTMLImageElement) => [image.naturalWidth, image.naturalHeight])).toEqual([480, 120]);
  await expect.poll(async () => (await savedBooks(page))?.letterhead.logo).toBeTruthy();
  await page.reload();
  await expect(example.locator("img")).toBeVisible();
  await page.getByRole("button", { name: "Remove" }).click();
  await expect(example.locator("img")).toHaveCount(0);

  await actAs(page, "Tom");
  await expect(page.getByText("Only an owner can change it.")).toBeVisible();
  await expect(page.getByLabel("Your address")).toHaveCount(0);
});

test("a customer's address stays when only their terms change", async ({ page }) => {
  await enterSample(page);
  await page.goto("/settings");
  await page.getByRole("button", { name: "Change Bluebird Market" }).click();
  await page.getByLabel("Days to pay").fill("21");
  await page.getByRole("listitem").getByRole("button", { name: "Save" }).click();
  await expect.poll(async () => (await savedBooks(page))?.customers.find(({ id }) => id === "bluebird")).toMatchObject({ termsDays: 21, address: "18 Orchard Street\nHood River, OR 97031" });
});

test("an invoice is shown as its customer would get it", async ({ page }) => {
  await enterSample(page);
  await page.goto(LATE);
  await drawer(page).getByRole("button", { name: /^Send/ }).click();
  await expect(drawer(page).getByRole("article")).toContainText("Hood River");
  await expect(drawer(page).getByText(ON_SERVER ? "A sample company sends no mail." : "Sending needs the server.")).toBeVisible();
  await drawer(page).getByRole("button", { name: "Back" }).click();
  await expect(drawer(page).getByRole("button", { name: /^Record payment/ })).toBeVisible();
  // Nobody has a draft's number yet, so it cannot be sent.
  await page.goto("/invoices?invoice=inv-halcyon");
  await expect(drawer(page).getByRole("button", { name: /^Send/ })).toHaveCount(0);
});

test("a private link opens the invoice for anybody, until it is replaced", async ({ page, browser }) => {
  test.skip(!ON_SERVER);
  await page.context().grantPermissions(["clipboard-read", "clipboard-write"]);
  await enterSample(page);
  await page.goto(LATE);
  const copied = () => page.evaluate(() => navigator.clipboard.readText());
  await drawer(page).getByRole("button", { name: "Copy link" }).click();
  await expect(drawer(page).getByRole("button", { name: "Replace link" })).toBeVisible();
  await expect.poll(copied).toContain("/i#");
  const link = await copied();

  const customer = await (await browser.newContext({ viewport: { width: 390, height: 800 } })).newPage();
  const asked: string[] = [];
  customer.on("request", (request) => asked.push(request.url()));
  await customer.goto(link);
  await expect(customer.getByRole("article")).toContainText("2,125.44");
  await expect(customer).toHaveTitle("Invoice 1005 from Fernhill Coffee");
  await expect(customer.locator('meta[name="robots"]')).toHaveAttribute("content", /noindex/);
  expect(asked.filter((url) => new URL(url).pathname.includes(link.split("#")[1] ?? "-"))).toEqual([]);
  expect(await customer.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
  for (const colorScheme of ["light", "dark"] as const) {
    await customer.emulateMedia({ colorScheme });
    await expectAccessible(customer);
  }
  const [file] = await Promise.all([customer.waitForEvent("download"), customer.getByRole("button", { name: "Download PDF" }).click()]);
  expect(file.suggestedFilename()).toBe("invoice-1005.pdf");

  await drawer(page).getByRole("button", { name: "Replace link" }).click();
  await expect.poll(copied).not.toBe(link);
  await customer.reload();
  await expect(customer.getByRole("heading", { name: "This link does not work any more" })).toBeVisible();
  await expectAccessible(customer);
});

test("an invoice goes out by mail, and the drawer says so", async ({ page }) => {
  test.skip(!ON_SERVER);
  const office = openOffice();
  await page.goto(linkFor(office.email));
  await page.getByLabel(/^Password/).fill("a long enough password");
  await page.getByRole("button", { name: "Join" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Overview" })).toBeVisible({ timeout: 15_000 });
  await page.goto("/invoices?invoice=new");
  // Without any customer, the form for one is open already.
  await drawer(page).getByLabel("Name").fill("Harbor Inn");
  await drawer(page).getByLabel("Email, for invoices").fill("pay@harbor.example");
  await drawer(page).getByRole("button", { name: "Add customer" }).click();
  await drawer(page).getByLabel("Description").first().fill("Whole bean");
  await drawer(page).getByLabel("Price each").first().fill("18.50");
  await drawer(page).getByRole("button", { name: /^Finalize/ }).click();
  await expect(drawer(page)).toHaveCount(0);
  await openRow(page, "Harbor Inn", "Invoice 1001");
  await drawer(page).getByRole("button", { name: /^Send/ }).click();
  await expect(drawer(page).getByLabel("To", { exact: true })).toHaveValue("pay@harbor.example");
  await drawer(page).getByLabel("To", { exact: true }).fill("nobody");
  await drawer(page).getByRole("button", { name: "Send invoice" }).click();
  await expect(drawer(page).getByText("This is not an email address.")).toBeVisible();
  await expectAccessible(page);
  await drawer(page).getByLabel("To", { exact: true }).fill("pay@harbor.example");
  await drawer(page).getByRole("button", { name: "Send invoice" }).click();
  await expect(page.getByText("Invoice 1001 is on its way to pay@harbor.example")).toBeVisible();
  await expect(drawer(page).getByText(/^Sent, .* by Ada Marsh/)).toBeVisible({ timeout: 15_000 });
});
