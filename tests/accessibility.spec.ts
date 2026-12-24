import AxeBuilder from "@axe-core/playwright";
import { type Page, expect, test } from "@playwright/test";

const settle = async (page: Page) => {
  await expect(page.getByRole("status", { name: /^Loading/ })).toHaveCount(0);
  await page.waitForTimeout(700);
};

const VIEWS: readonly { readonly name: string; readonly path: string; readonly keys?: string }[] = [
  { name: "queue", path: "/" },
  { name: "ledger", path: "/ledger" },
  { name: "bills", path: "/bills" },
  { name: "proposal", path: "/?proposal=p-cascadia" },
  { name: "proposal being edited", path: "/?proposal=p-northline", keys: "e" },
  { name: "proposal being rejected", path: "/?proposal=p-northline", keys: "r" },
  { name: "bank stop", path: "/?proposal=p-brightline-bank" },
  { name: "duplicate stop", path: "/?proposal=p-tidewater-dup" },
  { name: "decided proposal", path: "/?proposal=p-loom" },
  { name: "missing entry", path: "/ledger?entry=none" },
  { name: "palette", path: "/", keys: "ControlOrMeta+k" },
  { name: "shortcuts", path: "/", keys: "?" },
  { name: "missing page", path: "/nowhere" },
];

for (const colorScheme of ["light", "dark"] as const) {
  for (const { name, path, keys } of VIEWS) {
    test(`${name} is accessible, ${colorScheme}`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto(path);
      await settle(page);
      if (keys) {
        await page.keyboard.press(keys);
        await page.waitForTimeout(700);
      }
      const { violations } = await new AxeBuilder({ page }).analyze();
      expect(violations.map((violation) => `${violation.id}: ${violation.nodes.map((node) => node.target.join(" ")).join(", ")}`)).toEqual([]);
    });
  }
}

for (const width of [320, 390, 768, 2560]) {
  test(`nothing scrolls sideways at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 800 });
    for (const path of ["/", "/ledger", "/bills", "/?proposal=p-cascadia"]) {
      await page.goto(path);
      await settle(page);
      expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
    }
  });
}
