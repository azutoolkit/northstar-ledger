import AxeBuilder from "@axe-core/playwright";
import { type Locator, type Page, expect } from "@playwright/test";
import type { Books } from "../src/ledger/books";

export const ON_SERVER = Boolean(process.env.NORTHSTAR_API_URL);

const HEADERS = { "X-Requested-With": "northstar" };

/** Gives this browser a sample company of its own, unless it has one. */
export async function enterSample(page: Page): Promise<void> {
  if (!ON_SERVER || (await page.request.get("/v1/session")).ok()) return;
  expect((await page.request.post("/v1/sample", { data: {}, headers: HEADERS })).ok()).toBe(true);
}

/** What has been saved, in the browser or on the server. The screen is ahead of it. Null until the browser saves something. */
export const savedBooks = (page: Page): Promise<Books | null> =>
  page.evaluate(async (onServer) => {
    if (onServer) {
      const response = await fetch("/v1/books");
      return (await response.json()) as Books;
    }
    const saved = localStorage.getItem("northstar:books:12");
    return saved ? (JSON.parse(saved) as { books: Books }).books : null;
  }, ON_SERVER);

export const billFor = async (page: Page, proposalId: string): Promise<boolean> =>
  Boolean((await savedBooks(page))?.bills.some((bill) => bill.proposalId === proposalId));

export const row = (page: Page, vendor: string, text = ""): Locator =>
  page.getByRole("main").getByRole("button").filter({ hasText: vendor }).filter({ hasText: text });

export const drawer = (page: Page): Locator => page.getByRole("dialog");

export async function visit(page: Page, path = "/"): Promise<void> {
  await enterSample(page);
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
  await expect(page.getByRole("button", { name: new RegExp(`^${name}.*Sample data`) })).toBeVisible();
}

export async function setOutage(page: Page, on: boolean): Promise<void> {
  await page.getByRole("button", { name: /Sample data/ }).click();
  await page.getByText("Simulate an outage").click();
  await expect(page.getByRole("switch")).toBeChecked({ checked: on });
  await page.keyboard.press("Escape");
}

export async function expectAccessible(page: Page): Promise<void> {
  // Whatever is moving has a colour of its own on the way.
  await page.waitForTimeout(700);
  const { violations } = await new AxeBuilder({ page }).analyze();
  expect(violations.map(({ id, nodes }) => `${id}: ${nodes.map((node) => node.target.join(" ")).join(", ")}`)).toEqual([]);
}

/** What the page copied last. All browsers on a machine share one clipboard, so a page gets its own. */
export async function ownClipboard(page: Page): Promise<() => Promise<string>> {
  await page.evaluate(() => {
    let text = "";
    const own = { writeText: async (next: string) => void (text = next), readText: async () => text };
    Object.defineProperty(navigator, "clipboard", { value: own, configurable: true });
  });
  return () => page.evaluate(() => navigator.clipboard.readText());
}
