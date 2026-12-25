import { type Page, expect, test } from "@playwright/test";
import { TODAY } from "../src/data/clock";
import { drawer, expectAccessible, row, savedBooks, visit } from "./support";

const onServer = Boolean(process.env.NORTHSTAR_API_URL);

/** Days from the sample company's today, as a contract would write them. */
const day = (from: number): string => new Date(Date.parse(TODAY) + from * 86_400_000).toISOString().slice(0, 10);

const payment = (changes: object = {}) => ({ label: "Setup", invoice_date: "", due_date: "", amount: "", percent: "", discount: "", items: [], ...changes });

/** What the reader finds in the file. */
const contract = (changes: object = {}) => ({
  kind: "contract", seller: "Fernhill Coffee", buyer: "Harbor Books LLC", buyer_email: "accounts@harbor.example", buyer_address: "12 Pier Road\nPortland, ME 04101",
  number: "C-77", currency: "USD", subtotal: "10000.00", tax: "", tax_rate: "", total: "", days_to_pay: "15",
  recurring: { every: "none", label: "", amount: "", start: "", end: "" }, summary: "Coffee service set up for Harbor Books in three payments.",
  payments: [
    payment({ label: "40% on signing", percent: "40", invoice_date: day(0) }),
    payment({ label: "40% on delivery", percent: "40", invoice_date: day(40) }),
    payment({ label: "20% after a month", percent: "20", invoice_date: day(70) }),
  ],
  ...changes,
});

const fileOf = (answer: object) => `%PDF-1.7 ${crypto.randomUUID()}\n${JSON.stringify(answer)}`;

const upload = (page: Page, name: string, content: string) =>
  page.getByLabel("Contracts to upload").setInputFiles({ name, mimeType: "application/pdf", buffer: Buffer.from(content) });

async function openFile(page: Page, name: string) {
  await expect(row(page, name)).toHaveCount(1, { timeout: 15_000 });
  await row(page, name).click();
  await expect(drawer(page)).toContainText("All payments");
  return drawer(page);
}

test("uploading a contract is not offered when nobody could read it", async ({ page }) => {
  test.skip(onServer);
  await visit(page, "/invoices");
  await expect(page.getByRole("button", { name: "New invoice" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Upload a contract" })).toHaveCount(0);
});

test.describe("on the server", () => {
  test.skip(!onServer);

  test("two of three payments become drafts for a new customer, and the third one later", async ({ page }) => {
    await visit(page, "/invoices");
    const before = await savedBooks(page);
    await expect(page.getByRole("button", { name: "Upload a contract" })).toBeVisible();
    await upload(page, "harbor.pdf", fileOf(contract()));
    await expect(page.getByRole("region", { name: "Coming in" })).toContainText("Being read");
    let sheet = await openFile(page, "harbor.pdf");
    await expect(sheet).toContainText("Coffee service set up for Harbor Books in three payments.");
    await expect(sheet).toContainText("10,000.00");
    const original = await sheet.getByRole("link", { name: /harbor\.pdf/ }).getAttribute("href");
    const file = await page.request.get(original ?? "");
    expect([file.status(), file.headers()["content-type"], file.headers()["content-security-policy"]]).toEqual([200, "application/pdf", "sandbox; default-src 'none'"]);
    // Nothing is made or added before somebody says so.
    const read = await savedBooks(page);
    expect([read?.customers.length, read?.invoices.length]).toEqual([before?.customers.length, before?.invoices.length]);

    await sheet.getByLabel(/40% on signing/).check();
    await sheet.getByLabel(/40% on delivery/).check();
    await sheet.getByRole("button", { name: "Make 2 drafts" }).click();
    await expect(page.getByText("Add the customer first, or choose one.")).toBeVisible();
    await expect(sheet.getByLabel("Name")).toHaveValue("Harbor Books LLC");
    await expect(sheet.getByLabel("Email, for invoices")).toHaveValue("accounts@harbor.example");
    await expect(sheet.getByLabel("Address")).toHaveValue("12 Pier Road\nPortland, ME 04101");
    await sheet.getByRole("button", { name: "Add customer" }).click();
    await expect(sheet.getByRole("combobox", { name: "Customer" })).toBeFocused();
    await sheet.getByRole("button", { name: "Make 2 drafts, 8,000.00" }).click();
    await expect(page.getByText("2 drafts for Harbor Books LLC made")).toBeVisible();

    // The first is due to go out today.
    await sheet.getByRole("listitem").filter({ hasText: "40% on signing" }).getByRole("button", { name: /Draft/ }).click();
    await expect(sheet).toContainText("From harbor.pdf, contract C-77.");
    await sheet.getByRole("button", { name: "Finalize" }).click();
    await expect(page.getByText(/^Invoice \d+ finalized\. Harbor Books LLC owes/)).toBeVisible();
    await expect(drawer(page)).toHaveCount(0);

    // The rest is still listed, after a new visit too.
    await page.reload();
    await expect(row(page, "harbor.pdf", "1 of 3 payments not billed yet")).toHaveCount(1);
    sheet = await openFile(page, "harbor.pdf");
    await expect(sheet.getByRole("listitem").filter({ hasText: "40% on signing" }).getByRole("button", { name: /^Invoice \d+/ })).toBeVisible();
    await expect(sheet.getByRole("checkbox")).toHaveCount(1);
    await sheet.getByLabel(/20% after a month/).check();
    await sheet.getByRole("button", { name: "Make 1 draft" }).click();
    await expect(page.getByText("1 draft for Harbor Books LLC made")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(row(page, "harbor.pdf")).toHaveCount(0);
  });

  test("a draft for a day to come can be changed and saved, and not finalized yet", async ({ page }) => {
    await visit(page, "/invoices");
    await upload(page, "juniper.pdf", fileOf(contract({ buyer: "Juniper Hotels", payments: [payment({ label: "Autumn beans", amount: "10000.00", invoice_date: day(40) })] })));
    const sheet = await openFile(page, "juniper.pdf");
    // A customer the books know is chosen, and so is the only payment there is.
    await expect(sheet.getByRole("combobox", { name: "Customer" })).toHaveValue(/.+/);
    await sheet.getByRole("button", { name: "Make 1 draft" }).click();
    await sheet.getByRole("button", { name: /Draft for Juniper Hotels|Draft/ }).last().click();
    await expect(sheet).toContainText("Until then it stays a draft.");
    await sheet.getByRole("button", { name: "Finalize" }).click();
    await expect(page.getByText(/^This invoice is dated .*, and can be finalized from that day on\.$/)).toBeVisible();
    await sheet.getByLabel("Description").fill("Beans for the autumn");
    await sheet.getByRole("button", { name: "Save draft" }).click();
    await expect(page.getByText("Draft for Juniper Hotels saved")).toBeVisible();
    await expect.poll(async () => (await savedBooks(page))?.invoices.some(({ items }) => items[0]?.description === "Beans for the autumn")).toBe(true);
    await page.getByRole("main").getByText("Drafts", { exact: true }).click();
    await row(page, "Juniper Hotels", "Draft").first().click();
    await sheet.getByRole("button", { name: "See the file and all it asks for" }).click();
    await expect(sheet).toContainText("Autumn beans");
  });

  test("a file dropped on the page is taken, and put away when done", async ({ page }) => {
    await visit(page, "/invoices");
    const dropped = await page.evaluateHandle((content) => {
      const files = new DataTransfer();
      files.items.add(new File([content], "dropped.pdf", { type: "application/pdf" }));
      return files;
    }, fileOf(contract()));
    await page.dispatchEvent("main", "dragover", { dataTransfer: dropped });
    await expect(page.getByText("Drop contracts or invoices to make drafts of them")).toBeVisible();
    await page.dispatchEvent("main", "drop", { dataTransfer: dropped });
    await expect(page.getByText("Drop contracts or invoices to make drafts of them")).toHaveCount(0);
    const sheet = await openFile(page, "dropped.pdf");
    await sheet.getByRole("button", { name: "Done with this file" }).click();
    await expect(page.getByText("dropped.pdf put away.")).toBeVisible();
    await expect(row(page, "dropped.pdf")).toHaveCount(0);
  });

  test("the same file again opens the one that is there", async ({ page }) => {
    await visit(page, "/invoices");
    const content = fileOf(contract());
    await upload(page, "harbor.pdf", content);
    await expect(row(page, "harbor.pdf")).toHaveCount(1, { timeout: 15_000 });
    await upload(page, "harbor again.pdf", content);
    await expect(drawer(page)).toContainText("Coffee service set up for Harbor Books");
    await page.keyboard.press("Escape");
    await expect(row(page, "harbor")).toHaveCount(1);
  });

  test("a file that cannot be billed says why", async ({ page }) => {
    await visit(page, "/invoices");
    await upload(page, "ours.pdf", fileOf(contract({ seller: "Harbor Books", buyer: "Fernhill Coffee" })));
    await expect(page.getByText(/^This was sent to Fernhill Coffee.* Add it as a bill in the queue\.$/)).toBeVisible({ timeout: 15_000 });
    await expectAccessible(page);
    await page.getByRole("link", { name: "Overview" }).click();
    await expect(page.getByRole("link", { name: /1 contract could not be read/ })).toBeVisible();
    await page.getByRole("link", { name: "Invoices" }).click();
    await page.getByRole("button", { name: "Try again" }).click();
    await expect(page.getByText("Being read")).toBeVisible();
    await expect(page.getByText(/^This was sent to Fernhill Coffee/)).toBeVisible({ timeout: 15_000 });
    await page.getByRole("button", { name: "Dismiss" }).first().click();
    await expect(page.getByText("ours.pdf")).toHaveCount(0);
    await upload(page, "notes.pdf", "just text");
    await expect(page.getByText("Choose a PDF, a PNG or a JPEG.")).toBeVisible();
  });

  test("it all works from the keyboard", async ({ page }) => {
    await visit(page, "/invoices");
    await upload(page, "keys.pdf", fileOf(contract({ buyer: "Juniper Hotels" })));
    await expect(row(page, "keys.pdf")).toHaveCount(1, { timeout: 15_000 });
    await page.keyboard.press("j");
    await expect(row(page, "keys.pdf")).toBeFocused();
    await page.keyboard.press("Enter");
    const sheet = drawer(page);
    await expect(sheet).toContainText("All payments");
    const first = sheet.getByLabel(/40% on signing/);
    for (let presses = 0; presses < 12 && !(await first.evaluate((box) => box === document.activeElement)); presses++) await page.keyboard.press("Tab");
    await expect(first).toBeFocused();
    await page.keyboard.press("Space");
    for (let presses = 0; presses < 3; presses++) await page.keyboard.press("Tab");
    await expect(sheet.getByRole("button", { name: "Make 1 draft" })).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(page.getByText("1 draft for Juniper Hotels made")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(row(page, "keys.pdf")).toBeFocused();
  });

  test("it fits a phone, and anybody can use it in light and dark", async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 740 });
    await visit(page, "/invoices");
    await upload(page, "a contract with quite a long name that somebody never shortened.pdf", fileOf(contract({ number: "", tax_rate: "5", tax: "500.00", subtotal: "12000.00" })));
    await expect(row(page, "a contract with quite")).toHaveCount(1, { timeout: 15_000 });
    const sheet = await openFile(page, "a contract with quite");
    await expect(sheet).toContainText("Look at this first");
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
    expect(await sheet.getByRole("group").first().evaluate((part) => part.scrollWidth - part.clientWidth)).toBeLessThanOrEqual(0);
    expect(await sheet.locator("button, input, select, label").evaluateAll((parts) => parts.filter((part) => part.getBoundingClientRect().right > innerWidth).length)).toBe(0);
    await page.keyboard.press("Escape");
    await expect(drawer(page)).toHaveCount(0);

    await page.setViewportSize({ width: 1280, height: 860 });
    for (const colorScheme of ["light", "dark"] as const) {
      await page.emulateMedia({ colorScheme });
      await expectAccessible(page);
      await openFile(page, "a contract with quite");
      await expectAccessible(page);
      await page.keyboard.press("Escape");
      await expect(drawer(page)).toHaveCount(0);
    }
  });
});
