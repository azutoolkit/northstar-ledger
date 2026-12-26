import { type Page, expect, test } from "@playwright/test";
import { expectAccessible, enterSample } from "./support";

const settle = async (page: Page) => {
  await expect(page.getByRole("status", { name: /^Loading/ })).toHaveCount(0);
  await page.waitForTimeout(700);
};

const VIEWS: readonly { readonly name: string; readonly path: string; readonly keys?: string }[] = [
  { name: "overview", path: "/overview" },
  { name: "queue", path: "/" },
  { name: "ledger", path: "/ledger" },
  { name: "bills", path: "/bills" },
  { name: "bills being paid", path: "/bills?pay=bills" },
  { name: "credit", path: "/bills?credit=vc-tidewater" },
  { name: "new credit", path: "/bills?credit=new" },
  { name: "credit in the queue", path: "/?proposal=p-cascadia-credit", keys: "e" },
  { name: "payments", path: "/payments" },
  { name: "invoices", path: "/invoices" },
  { name: "new invoice", path: "/invoices?invoice=new" },
  { name: "draft invoice", path: "/invoices?invoice=inv-halcyon" },
  { name: "late invoice", path: "/invoices?invoice=inv-bluebird-2026-11-20" },
  { name: "invoice being paid", path: "/invoices?invoice=inv-oakline-2026-12-15", keys: "p" },
  { name: "invoice being credited", path: "/invoices?invoice=inv-oakline-2026-12-15", keys: "c" },
  { name: "invoice being sent", path: "/invoices?invoice=inv-bluebird-2026-11-20", keys: "s" },
  { name: "accounts", path: "/accounts" },
  { name: "vendors", path: "/vendors" },
  { name: "new vendor", path: "/vendors?vendor=new" },
  { name: "1099", path: "/reports/1099" },
  { name: "vendor", path: "/vendors/tidewater" },
  { name: "vendor with a bill", path: "/vendors/tidewater?credit=vc-tidewater" },
  { name: "missing vendor", path: "/vendors/nobody" },
  { name: "customers", path: "/customers" },
  { name: "customer", path: "/customers/bluebird" },
  { name: "new invoice for a customer", path: "/customers/bluebird", keys: "n" },
  { name: "bank", path: "/bank" },
  { name: "deposit for two invoices", path: "/bank?line=line-41" },
  { name: "unexplained bank line", path: "/bank?line=line-40" },
  { name: "matched bank line", path: "/bank?line=line-1" },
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
      await enterSample(page);
      await page.goto(path);
      await settle(page);
      if (keys) {
        await page.keyboard.press(keys);
      }
      await expectAccessible(page);
    });
  }
}

const NARROW = {
  pages: ["/", "/overview", "/ledger", "/bills", "/payments", "/invoices", "/bank"],
  "pages of settings and people": ["/settings", "/settings/invoices", "/settings/connections", "/settings/people", "/settings/account", "/accounts", "/vendors", "/vendors/tidewater", "/customers", "/customers/bluebird", "/customers/bluebird/statement"],
  drawers: ["/bank?line=line-41", "/?proposal=p-cascadia", "/bills?pay=bills", "/bills?credit=vc-tidewater", "/bills?credit=new", "/invoices?invoice=new", "/invoices?invoice=inv-bluebird-2026-11-20"],
} as const;

for (const width of [320, 390, 768, 2560]) {
  for (const [kind, paths] of Object.entries(NARROW)) {
    test(`none of the ${kind} scrolls sideways at ${width}px`, async ({ page }) => {
      await page.setViewportSize({ width, height: 800 });
      for (const path of paths) {
        await enterSample(page);
        await page.goto(path);
        await settle(page);
        expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
        // A drawer clips what does not fit, so the page itself never shows it.
        const clipped = await page.getByRole("dialog").locator("button, input:not(.sr-only), select, label, td").evaluateAll((elements) =>
          elements.filter((element) => element.getBoundingClientRect().right > innerWidth).map((element) => element.textContent),
        );
        expect(clipped).toEqual([]);
      }
    });
  }
}
