import { type Page, expect, test } from "@playwright/test";
import { expectAccessible, openRow, row, savedBooks, visit } from "./support";

const onServer = Boolean(process.env.NORTHSTAR_API_URL);

const bill = (changes: object = {}) => ({
  kind: "bill", vendor: "Tidewater Packaging", number: "TP-31000", bill_date: "2026-12-22", due_date: "2027-01-21", currency: "USD", total: "980.00",
  lines: [{ description: "Mailer boxes", amount: "980.00" }], bank_last4: "5561", purchase_order: null, account: "5050", summary: "Mailer boxes for January", ...changes,
});

const add = (page: Page, name: string, answer: object | string) =>
  page.getByLabel("Bills to add").setInputFiles({
    name,
    mimeType: "application/pdf",
    buffer: Buffer.from(typeof answer === "string" ? answer : `%PDF-1.7 ${crypto.randomUUID()}\n${JSON.stringify(answer)}`),
  });

test("adding a bill is not offered when nobody could read it", async ({ page }) => {
  test.skip(onServer);
  await visit(page);
  await expect(page.getByRole("button", { name: "Add a bill" })).toHaveCount(0);
});

test.describe("on the server", () => {
  test.skip(!onServer);

  test("a bill is read, waits in the queue and can be approved", async ({ page }) => {
    await visit(page);
    await expect(page.getByRole("button", { name: "Add a bill" })).toBeVisible();
    await add(page, "tidewater-december.pdf", bill());
    const incoming = page.getByRole("region", { name: "Coming in" });
    await expect(incoming).toContainText("Being read");
    await expect(incoming).toBeHidden({ timeout: 15_000 });
    const sheet = await openRow(page, "Tidewater Packaging", "Mailer boxes for January");
    await expect(sheet).toContainText("980.00");
    const original = await sheet.getByRole("link", { name: /tidewater-december\.pdf/ }).getAttribute("href");
    const file = await page.request.get(original ?? "");
    expect([file.status(), file.headers()["content-type"], file.headers()["content-security-policy"]]).toEqual([200, "application/pdf", "sandbox; default-src 'none'"]);
    await page.keyboard.press("a");
    await expect(page.getByText("Posted 980.00 to Tidewater Packaging")).toBeVisible();
    await expect.poll(async () => (await savedBooks(page))?.bills.some((one) => one.number === "TP-31000")).toBe(true);
  });

  test("a credit is told from a bill, and waits for a person", async ({ page }) => {
    await visit(page);
    await add(page, "credit.pdf", bill({ kind: "credit", number: "TC-9", total: "61.00", lines: [{ description: "Torn boxes", amount: "61.00" }], summary: "Torn boxes went back" }));
    const waiting = row(page, "Tidewater Packaging", "Torn boxes went back");
    await expect(waiting).toContainText("Credit", { timeout: 15_000 });
    await waiting.click();
    await page.keyboard.press("a");
    await expect(page.getByText("Posted a credit of 61.00 from Tidewater Packaging")).toBeVisible();
    await expect.poll(async () => (await savedBooks(page))?.vendorCredits.find(({ number }) => number === "TC-9")?.amount).toBe(61_00);
  });

  test("a usual bill is posted without anybody", async ({ page }) => {
    await visit(page);
    await add(page, "loom.pdf", bill({ vendor: "Loom Hosting, Inc.", number: "LH-59000", total: "289.00", lines: [{ description: "Hosting", amount: "289.00" }], bank_last4: "1178", account: "5010", summary: "Hosting for January" }));
    await expect.poll(async () => (await savedBooks(page))?.bills.some((one) => one.number === "LH-59000"), { timeout: 15_000 }).toBe(true);
    await page.getByRole("button", { name: /Handled automatically today/ }).click();
    await expect(row(page, "Loom Hosting", "Hosting for January")).toHaveCount(1);
  });

  test("a new vendor's bank account is confirmed first", async ({ page }) => {
    await visit(page);
    await add(page, "fern.pdf", bill({ vendor: "Fern & Field Signs", number: "7", bank_last4: "0042", summary: "Shop sign" }));
    await expect(row(page, "Fern & Field Signs")).toHaveCount(1, { timeout: 15_000 });
    const sheet = await openRow(page, "Fern & Field Signs", "bank account not confirmed");
    await expect(sheet).toContainText("The bank account is new");
    await expectAccessible(page);
    await expect(sheet.getByRole("button", { name: "Approve" })).toBeDisabled();
    await sheet.getByText(/I called Fern/).click();
    await sheet.getByRole("button", { name: "Approve" }).click();
    await expect(page.getByText("Posted 980.00 to Fern & Field Signs")).toBeVisible();
    await expect.poll(async () => (await savedBooks(page))?.vendors.find((one) => one.name === "Fern & Field Signs")?.bankLast4).toBe("0042");
  });

  test("a file that is no bill says so, and can be put away", async ({ page }) => {
    await visit(page);
    await add(page, "menu.pdf", bill({ kind: "neither" }));
    await expect(page.getByText("This does not look like a bill.")).toBeVisible({ timeout: 15_000 });
    await expectAccessible(page);
    await page.getByRole("button", { name: "Try again" }).click();
    await expect(page.getByText("Being read")).toBeVisible();
    await expect(page.getByText("This does not look like a bill.")).toBeVisible({ timeout: 15_000 });
    await page.getByRole("button", { name: "Dismiss" }).first().click();
    await expect(page.getByText("menu.pdf")).toHaveCount(0);
  });

  test("a file of another kind is refused at once", async ({ page }) => {
    await visit(page);
    await add(page, "notes.pdf", "just text");
    await expect(page.getByText("Choose a PDF, a PNG or a JPEG.")).toBeVisible();
  });
});
