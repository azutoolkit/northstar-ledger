import { type Page, expect, test } from "@playwright/test";
import { actAs, drawer, enterSample, expectAccessible, openRow, row, savedBooks, visit } from "./support";

const credited = async (page: Page, number: string) => (await savedBooks(page))?.bills.find((bill) => bill.number === number)?.credited ?? 0;

test("a bill is split over two accounts", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Quill Office Supply");
  await page.keyboard.press("e");
  await sheet.getByLabel("Amount").fill("300.00");
  await sheet.getByRole("button", { name: "Split over several accounts" }).click();
  await expect(sheet.getByRole("button", { name: /approve/i })).toBeDisabled();
  await sheet.getByLabel("Account 2", { exact: true }).selectOption("1510");
  await sheet.getByLabel("Amount 1").fill("120.00");
  await sheet.getByLabel("Amount 2").fill("179.00");
  await expect(sheet.getByRole("status")).toContainText("1.00");
  await sheet.getByLabel("Amount 2").fill("180.00");
  await expect(sheet.getByText("All of it is assigned")).toBeVisible();
  await expectAccessible(page);
  await expect(sheet.getByRole("table")).toContainText("Equipment");
  await sheet.getByRole("button", { name: "Save and approve" }).click();
  await expect(page.getByText("Posted 300.00 to Quill Office Supply")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.bills.find((bill) => bill.number === "Q-8010")?.split?.map(({ account, amount }) => [account, amount]))
    .toEqual([["5050", 120_00], ["1510", 180_00]]);
});

test("a credit in the queue is approved and used on a bill", async ({ page }) => {
  await visit(page);
  const sheet = await openRow(page, "Cascadia Green Importers", "Credit");
  await expect(sheet).toContainText("Credit CM-412");
  await expectAccessible(page);
  await page.keyboard.press("a");
  await expect(page.getByText("Posted a credit of 742.00 from Cascadia Green Importers")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.vendorCredits.some(({ number }) => number === "CM-412")).toBe(true);
});

test("a credit pays part of a bill, and can be taken off again", async ({ page }) => {
  await enterSample(page);
  await page.goto("/bills?credit=vc-tidewater");
  const sheet = drawer(page);
  await expect(sheet).toContainText("Credit CR-204");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: /^Use credit CR-204/ }).first().click();
  const number = /Bill (\S+)/.exec((await sheet.getByRole("link", { name: /^Bill / }).first().textContent()) ?? "")?.[1] ?? "";
  await sheet.getByLabel("Amount").fill("999.00");
  await expect(sheet.getByText("At most 186.50")).toBeVisible();
  await sheet.getByLabel("Amount").fill("86.50");
  await sheet.getByRole("button", { name: "Use 86.50" }).click();
  await expect(page.getByText(`Used 86.50 on bill ${number}`)).toBeVisible();
  await expect.poll(() => credited(page, number)).toBe(86_50);

  await sheet.getByRole("link", { name: `Bill ${number}` }).first().click();
  await expect(sheet).toContainText("86.50 used");
  await expect(sheet).toContainText("100.00 left");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Take back" }).click();
  await expect.poll(() => credited(page, number)).toBe(0);
});

test("a credit without a file is typed in, and only an owner enters a large one", async ({ page }) => {
  await visit(page, "/bills");
  await actAs(page, "Tom");
  await page.getByRole("main").getByText("Credits", { exact: true }).click();
  await page.getByRole("button", { name: "Add a credit" }).click();
  const sheet = drawer(page);
  await expect(sheet.getByLabel("Vendor")).toBeFocused();
  await sheet.getByLabel("Vendor").selectOption({ label: "Loom Hosting" });
  await expect(sheet.getByLabel("Account")).toHaveValue("5010");
  await sheet.getByLabel("Credit number").fill("LC-1");
  await sheet.getByLabel("Dated").fill("2026-12-20");
  await sheet.getByLabel("Amount").fill("10,000.01");
  await sheet.getByLabel("Reason").fill("Two days without service");
  await sheet.getByRole("button", { name: "Add credit" }).click();
  await expect(sheet.getByRole("alert")).toContainText("only an owner may do this");
  await sheet.getByLabel("Amount").fill("40.00");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Add credit" }).click();
  await expect(page.getByText("Recorded a credit of 40.00 from Loom Hosting")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.vendorCredits.find(({ number }) => number === "LC-1")?.amount).toBe(40_00);
  await page.keyboard.press("Escape");
  await expect(row(page, "Loom Hosting", "40.00")).toHaveCount(1);
});

test("money the vendor sent instead settles the credit", async ({ page }) => {
  await enterSample(page);
  await page.goto("/bills?credit=new");
  const sheet = drawer(page);
  await sheet.getByLabel("Vendor").selectOption({ label: "Loom Hosting" });
  await sheet.getByLabel("Credit number").fill("LC-2");
  await sheet.getByLabel("Dated").fill("2026-12-20");
  await sheet.getByLabel("Amount").fill("640.00");
  await sheet.getByLabel("Reason").fill("Paid twice");
  await sheet.getByRole("button", { name: "Add credit" }).click();
  await expect.poll(async () => (await savedBooks(page))?.vendorCredits.some(({ number }) => number === "LC-2")).toBe(true);
  await visit(page, "/bank");
  await openRow(page, "TRANSFER REF 88213");
  await sheet.getByText("Credits", { exact: true }).click();
  await sheet.getByRole("checkbox", { name: /Credit LC-2/ }).check();
  await expect(sheet.getByRole("table")).toContainText("Accounts Payable");
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Match" }).click();
  await expect(row(page, "TRANSFER REF 88213")).toHaveCount(0);
  await page.getByRole("link", { name: "Bills" }).click();
  await page.getByRole("main").getByText("Credits", { exact: true }).click();
  await expect(row(page, "Loom Hosting", "Paid out")).toHaveCount(1);
});

test("a credit is offered where bills are paid", async ({ page }) => {
  await enterSample(page);
  await page.goto("/bills?pay=bills");
  const sheet = drawer(page);
  await expect(sheet.getByRole("button", { name: /^Use credit CR-204/ }).first()).toBeVisible();
  await expectAccessible(page);
});
