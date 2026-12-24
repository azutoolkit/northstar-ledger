import { type Locator, type Page, expect } from "@playwright/test";

export const row = (page: Page, vendor: string, text = ""): Locator =>
  page.getByRole("main").getByRole("button").filter({ hasText: vendor }).filter({ hasText: text });

export const drawer = (page: Page): Locator => page.getByRole("dialog");

export async function visit(page: Page, path = "/"): Promise<void> {
  await page.goto(path);
  await expect(page.getByRole("status", { name: /^Loading/ })).toHaveCount(0);
  await expect(page.getByRole("main").getByRole("button").first()).toBeAttached();
}

export async function openRow(page: Page, vendor: string, text?: string): Promise<Locator> {
  // A row that changes group is briefly in both while it moves.
  await expect(row(page, vendor, text)).toHaveCount(1);
  await row(page, vendor, text).click();
  await expect(drawer(page)).toBeVisible();
  return drawer(page);
}

export async function actAs(page: Page, name: string): Promise<void> {
  await page.getByRole("button", { name: /Sample data/ }).click();
  await page.getByText(name, { exact: true }).click();
  await page.keyboard.press("Escape");
}

export async function setOutage(page: Page, on: boolean): Promise<void> {
  await page.getByRole("button", { name: /Sample data/ }).click();
  await page.getByText("Simulate an outage").click();
  await expect(page.getByRole("switch")).toBeChecked({ checked: on });
  await page.keyboard.press("Escape");
}
