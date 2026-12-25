import { readFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { actAs, drawer, expectAccessible, openRow, row, savedBooks, visit } from "./support";

const paidOn = async (page: Parameters<typeof savedBooks>[0], number: string) => (await savedBooks(page))?.bills.find((bill) => bill.number === number)?.paid;

test("two bills are paid with one file", async ({ page }) => {
  await visit(page, "/bills");
  await page.getByRole("button", { name: "Pay bills" }).click();
  const sheet = drawer(page);
  await expect(sheet.getByText("No confirmed bank details").first()).toBeVisible();
  await sheet.getByRole("checkbox", { name: /Saltbox/ }).check();
  await sheet.getByRole("checkbox", { name: /Bill LH-57951/ }).check();
  await sheet.getByLabel("Amount for bill LH-57951").fill("9,000.00");
  await expect(sheet.getByText("Only 289.00 is owed")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Prepare payment" })).toBeDisabled();
  await sheet.getByLabel("Amount for bill LH-57951").fill("89.00");
  await expect(sheet.getByText(/^1,189.00 to 2 vendors/)).toBeVisible();
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Prepare payment" }).click();

  await expect(page).toHaveURL(/\/payments\?payment=/);
  await expect(sheet.getByText("Waits to be released")).toBeVisible();
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Release 1,189.00" }).click();
  await expect(sheet.getByText("Ready for the bank")).toBeVisible();
  await expect(sheet.getByText("Bank pays on")).toBeVisible();
  await expect.poll(async () => (await savedBooks(page))?.paymentRuns.map(({ status }) => status)).toEqual(["RELEASED"]);
  const downloading = page.waitForEvent("download");
  await sheet.getByRole("button", { name: "Download file" }).click();
  const download = await downloading;
  expect(download.suggestedFilename()).toBe("payment-1.txt");
  const lines = (await readFile(await download.path(), "ascii")).split("\r\n");
  expect(lines[0]).toMatch(/^101 123456780/);
  expect(lines.filter((line) => line.startsWith("6")).map((line) => [line.slice(12, 29).trim(), Number(line.slice(29, 39))])).toEqual([["555007016", 1_100_00], ["555001178", 89_00]]);
  await sheet.getByRole("button", { name: "I uploaded it" }).click();
  await expect(sheet.getByText(/^Sent .*2 bills paid$/)).toBeVisible();
  await expect.poll(() => paidOn(page, "LH-57951")).toBe(89_00);
  await sheet.getByRole("link", { name: "Bill LH-57951" }).click();
  await expect(drawer(page).getByRole("button", { name: "Take back" })).toHaveCount(1);
});

test("a large payment needs a second person", async ({ page }) => {
  await visit(page, "/bills");
  await openRow(page, "Cascadia Green Importers");
  const sheet = drawer(page);
  await sheet.getByRole("link", { name: "Pay", exact: true }).click();
  await expect(sheet.getByRole("checkbox", { name: /Cascadia/ })).toBeChecked();
  await sheet.getByRole("checkbox", { name: /Tidewater/ }).check();
  await sheet.getByRole("button", { name: "Prepare payment" }).click();
  await expect(sheet.getByText("Above 10,000.00, so somebody else has to release it too.")).toBeVisible();
  await sheet.getByRole("button", { name: /^Release/ }).click();
  await expect(sheet.getByText("You released it. Somebody else has to do so too.")).toBeVisible();
  await expect(sheet.getByRole("button", { name: /^Release/ })).toHaveCount(0);
  await expect.poll(async () => (await savedBooks(page))?.paymentRuns[0]?.releases.length).toBe(1);

  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0);
  await actAs(page, "Tom");
  await openRow(page, "Payment 1");
  await sheet.getByRole("button", { name: /^Release/ }).click();
  await expect(sheet.getByText("Ready for the bank")).toBeVisible();
  await expect(sheet.getByText("And by")).toBeVisible();

  await sheet.getByRole("button", { name: "Not used" }).click();
  await expect(sheet.getByText(/^If your bank has the file, it pays anyway/)).toBeVisible();
  await expectAccessible(page);
  await sheet.getByRole("button", { name: "Nobody uploaded it" }).click();
  await expect(sheet.getByText("Cancelled", { exact: true })).toBeVisible();
});

test("a bill in a payment is not paid a second time", async ({ page }) => {
  await visit(page, "/bills");
  await page.getByRole("button", { name: "Pay bills" }).click();
  const sheet = drawer(page);
  await sheet.getByRole("checkbox", { name: /Saltbox/ }).check();
  await sheet.getByRole("button", { name: "Prepare payment" }).click();
  await expect(sheet.getByText("Waits to be released")).toBeVisible();
  await sheet.getByRole("link", { name: /^Bill SB-219/ }).click();
  await expect(sheet.getByText("In payment 1, which was not sent yet")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Record payment" })).toHaveCount(0);
  await page.keyboard.press("Escape");
  await expect(row(page, "Saltbox")).toHaveCount(1);
});
