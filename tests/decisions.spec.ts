import { expect, test } from "@playwright/test";
import { actAs, billFor, drawer, openRow, row, setOutage, visit, enterSample, expectAccessible, savedBooks } from "./support";

test("approving posts the entry, and undo reverses it", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Meridian Machine Works");
  await expect(sheet.getByText("Balanced")).toBeVisible();
  await sheet.getByRole("button", { name: "Approve" }).click();
  await expect(drawer(page)).toHaveCount(0);
  await expect(row(page, "Meridian")).toHaveCount(0);
  await expect(page.getByText("Posted 1,284.50 to Meridian Machine Works")).toBeVisible();

  await page.keyboard.press("z");
  await expect(page.getByText(/Back in the queue\. Entry \d+ reverses the posting/)).toBeVisible();
  await expect(row(page, "Meridian")).toHaveCount(1);

  await page.getByRole("link", { name: "Ledger" }).click();
  // The posting and its reversal both stay in the books.
  await expect(row(page, "Meridian")).toHaveCount(2);
});

test("a decision survives a reload and shows in the ledger and the bills", async ({ page }) => {
  await visit(page);
  await openRow(page, "Meridian");
  await page.keyboard.press("a");
  await expect(row(page, "Meridian")).toHaveCount(0);
  await expect.poll(() => billFor(page, "p-meridian")).toBe(true);
  await visit(page);
  await expect(row(page, "Meridian")).toHaveCount(0);
  await page.getByRole("link", { name: "Bills" }).click();
  await expect(row(page, "Meridian")).toHaveCount(1);
  await page.getByRole("link", { name: "Ledger" }).click();
  await expect(row(page, "Meridian")).toHaveCount(1);
});

test("editing recalculates the entry before it is posted", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Northline Power & Gas");
  await page.keyboard.press("e");
  await sheet.getByLabel("Amount").fill("1,700.00");
  await expect(sheet.getByRole("table").getByText("1,700.00")).toHaveCount(4);
  await sheet.getByRole("button", { name: "Save and approve" }).click();
  await expect(page.getByText("Posted 1,700.00 to Northline Power & Gas")).toBeVisible();
});

test("an amount that is not money cannot be approved", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Northline Power & Gas");
  await page.keyboard.press("e");
  await sheet.getByLabel("Amount").fill("12.345");
  await expect(sheet.getByRole("button", { name: /approve/i })).toBeDisabled();
});

test("rejecting needs a reason and can be undone", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Quill Office Supply");
  await page.keyboard.press("r");
  await expect(sheet.getByRole("button", { name: "Reject bill" })).toBeDisabled();
  await sheet.getByLabel("Why reject it?").fill("The total is wrong");
  await page.keyboard.press("Enter");
  await expect(row(page, "Quill")).toHaveCount(0);
  await page.getByRole("button", { name: "Undo" }).click();
  await expect(row(page, "Quill")).toHaveCount(1);
});

test("a duplicate can only be rejected", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Tidewater Packaging", "Same number");
  await expect(sheet.getByRole("button", { name: "Approve" })).toHaveCount(0);
  await page.keyboard.press("a");
  await expect(sheet).toBeVisible();
  await page.keyboard.press("r");
  await sheet.getByRole("button", { name: "Reject bill" }).click();
  await expect(row(page, "Tidewater Packaging", "Same number")).toHaveCount(0);
});

test("a changed bank account needs a call and two people", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Brightline Freight");
  await expect(sheet.getByRole("button", { name: "Give first approval" })).toBeDisabled();
  await page.keyboard.press("a");
  await expect(sheet).toBeVisible();
  await sheet.getByRole("checkbox").check();
  await sheet.getByRole("button", { name: "Give first approval" }).click();
  await expect(page.getByText("Approved. Brightline Freight needs one more person.")).toBeVisible();

  await actAs(page, "Tom");
  // The key opens it instead of approving it from the list: whoever comes second has to see what changed.
  await expect(row(page, "Brightline Freight")).toHaveCount(1);
  // The list takes the focus back from the menu while the row moves to its new group.
  await expect(async () => {
    await row(page, "Brightline Freight").focus();
    await page.keyboard.press("a");
    await expect(sheet).toBeVisible({ timeout: 1000 });
  }).toPass();
  await expect(sheet).toContainText(/The bank account changed\s*From •+4402\s*to •+7731\s*Elena \w+ confirmed it with Brightline Freight\./);
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Approve" }).click();
  await expect(page.getByText("Posted 655.20 to Brightline Freight")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.vendors.find((one) => one.id === "brightline")?.bankLast4).toBe("7731");
  await page.keyboard.press("z");
  await expect.poll(async () => (await savedBooks(page))?.vendors.find((one) => one.id === "brightline")?.bankLast4).toBe("4402");
});

test("a bill without a bank account says so, and waits for a person", async ({ page }) => {
  await visit(page);
  await row(page, "Quill Office Supply").focus();
  await page.keyboard.press("a");
  await expect(drawer(page)).toContainText("No bank account on this bill");
  await expectAccessible(page);
  await page.keyboard.press("a");
  await expect(page.getByText(/to Quill Office Supply/)).toBeVisible();
});

test("a bill cannot be posted ahead of time", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Meridian Machine Works");
  await page.keyboard.press("e");
  await sheet.getByLabel("Posting date").fill("2026-12-25");
  await expect(sheet.getByText("This date is in the future")).toBeVisible();
  await expect(sheet.getByRole("button", { name: /approve/i })).toBeDisabled();
});

test("a closed period needs another posting date", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Alder & Moss LLP");
  await expect(sheet.getByRole("button", { name: "Approve" })).toBeDisabled();
  await sheet.getByRole("button", { name: "Post on Dec 24" }).click();
  await sheet.getByRole("button", { name: /approve/i }).click();
  await expect(page.getByText("Posted 1,500.00 to Alder & Moss LLP")).toBeVisible();
});

test("a large bill needs two different people", async ({ page }) => {
  await visit(page);
  await openRow(page, "Cascadia Green Importers", "12,650.00");
  await page.keyboard.press("a");
  await expect(page.getByText("Approved. Cascadia Green Importers needs one more person.")).toBeVisible();
  await openRow(page, "Cascadia Green Importers", "1 of 2");
  await expect(drawer(page).getByRole("button", { name: /approv/i })).toHaveCount(0);
  await page.keyboard.press("Escape");
  await expect(drawer(page)).toHaveCount(0);

  await actAs(page, "Tom");
  await openRow(page, "Cascadia Green Importers", "12,650.00");
  await page.keyboard.press("a");
  await expect(page.getByText("Posted 12,650.00 to Cascadia Green Importers")).toBeVisible();
});

test("an outage puts the bill back and offers to try again", async ({ page }) => {
  await visit(page);
  await setOutage(page, true);
  await openRow(page, "Meridian");
  await page.keyboard.press("a");
  await expect(page.getByText("That was not saved. The ledger could not be reached.")).toBeVisible();
  await expect(row(page, "Meridian")).toHaveCount(1);
  await setOutage(page, false);
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(row(page, "Meridian")).toHaveCount(0);
  await page.getByRole("link", { name: "Ledger" }).click();
  await expect(row(page, "Meridian")).toHaveCount(1);
});

test("a bill decided in another tab is not decided twice", async ({ page, context }) => {
  await visit(page);
  await openRow(page, "Meridian");
  const other = await context.newPage();
  await visit(other);
  await openRow(other, "Meridian");
  await other.keyboard.press("a");
  await expect.poll(() => billFor(other, "p-meridian")).toBe(true);
  await page.bringToFront();
  await page.keyboard.press("a");
  await enterSample(page);
  await page.goto("/ledger");
  await expect(row(page, "Meridian")).toHaveCount(1);
});

test("an unreachable ledger explains itself and recovers", async ({ page }) => {
  await page.addInitScript(() => {
    if (!sessionStorage.getItem("northstar:outage")) sessionStorage.setItem("northstar:outage", "on");
  });
  await enterSample(page);
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "The ledger could not be reached" })).toBeVisible();
  await setOutage(page, false);
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(row(page, "Meridian")).toHaveCount(1);
});

test("the queue can be emptied, and says so", async ({ page }) => {
  test.setTimeout(60_000);
  await visit(page);
  const rows = page.getByRole("main").getByRole("listitem");
  const waiting = page.getByRole("heading", { name: "All caught up" });
  for (let left = await rows.count(); left > 0; left--) {
    await expect(rows).toHaveCount(left);
    await rows.first().getByRole("button").click();
    await page.keyboard.press("r");
    await drawer(page).getByLabel("Why reject it?").fill("Not ours");
    await page.keyboard.press("Enter");
    await expect(drawer(page)).toHaveCount(0);
  }
  await expect(waiting).toBeVisible();
});
