import { expect, test } from "@playwright/test";
import { ON_SERVER, drawer, openRow, row, visit, enterSample } from "./support";

test("the queue works without a pointer", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("j");
  await expect(row(page, "Alder & Moss LLP")).toBeFocused();
  await page.keyboard.press("j");
  await page.keyboard.press("k");
  await expect(row(page, "Alder & Moss LLP")).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(drawer(page)).toContainText("Alder & Moss LLP");
  await page.keyboard.press("j");
  await expect(drawer(page)).toContainText("Brightline Freight");
  await page.keyboard.press("Escape");
  await expect(drawer(page)).toHaveCount(0);
  await expect(row(page, "Brightline Freight")).toBeFocused();
});

test("approving from the list moves on to the next bill", async ({ page }) => {
  await visit(page);
  await row(page, "Northline").focus();
  await page.keyboard.press("a");
  await expect(row(page, "Northline")).toHaveCount(0);
  await expect(row(page, "Meridian")).toBeFocused();
});

test("a rejected bill does not come back while the next one is still being read", async ({ page }) => {
  test.skip(!ON_SERVER, "Holds answers of the server back.");
  await visit(page);
  const reject = async (vendor: string) => {
    await row(page, vendor).focus();
    await page.keyboard.press("r");
    await drawer(page).getByLabel("Why reject it?").fill("Not ours");
    await page.keyboard.press("Enter");
    await expect(drawer(page)).toHaveCount(0);
  };
  const { promise: nextIsRejected, resolve: letBooksArrive } = Promise.withResolvers<undefined>();
  const { promise: hasBeenSeen, resolve: letBillArrive } = Promise.withResolvers<undefined>();
  await page.route("**/v1/books", async (route) => {
    await nextIsRejected;
    await route.continue();
  });
  await page.route("**/v1/proposals/p-meridian", async (route) => {
    await hasBeenSeen;
    await route.continue().catch(() => undefined);
  });
  const booksAskedAgain = page.waitForRequest("**/v1/books");
  await reject("Northline");
  await booksAskedAgain;
  const secondIsSaved = page.waitForResponse("**/v1/proposals/p-meridian/reject");
  await reject("Meridian");
  letBooksArrive(undefined);
  await secondIsSaved;
  // Long enough for the first bill to be shown again, if it were.
  await page.waitForTimeout(700);
  await expect(row(page, "Northline")).toHaveCount(0);
  await expect(row(page, "Meridian")).toHaveCount(0);
  letBillArrive(undefined);
});

test("a bill read before it was approved does not bring it back", async ({ page }) => {
  test.skip(!ON_SERVER, "The browser answers in order.");
  await visit(page);
  let reads = 0;
  await page.route("**/v1/proposals/p-northline", async (route) => {
    const response = await route.fetch();
    // The first answer is from before the approval, and arrives after it.
    if (reads++ === 0) await page.waitForResponse("**/v1/books");
    await route.fulfill({ response }).catch(() => undefined);
  });
  await page.route("**/v1/proposals/p-northline/approve", async (route) => {
    await expect.poll(() => reads).toBeGreaterThan(0);
    await route.continue();
  });
  await row(page, "Northline").focus();
  await page.keyboard.press("a");
  await page.waitForResponse("**/v1/books");
  // Long enough for the late answer to be shown, if it were.
  await page.waitForTimeout(700);
  await expect(row(page, "Northline")).toHaveCount(0);
});

test("a stopped bill is opened, never approved from the list", async ({ page }) => {
  await visit(page);
  await row(page, "Brightline").focus();
  await page.keyboard.press("a");
  await expect(drawer(page)).toContainText("The bank account changed");
});

test("without a chosen bill, A does nothing but explain", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("a");
  await expect(page.getByText("Choose a bill first. J and K move through the list.")).toBeVisible();
});

test("keys act on the bill in the drawer when it was opened by a link", async ({ page }) => {
  await enterSample(page);
  await page.goto("/?proposal=p-northline");
  await expect(drawer(page)).toBeVisible();
  await page.keyboard.press("e");
  await expect(drawer(page).getByLabel("Amount")).toBeVisible();
  await expect(page.getByText("Choose a bill first")).toHaveCount(0);
});

test("Enter and then A, as fast as keys can go, acts in the drawer and not on the list", async ({ page }) => {
  await visit(page);
  await row(page, "Northline").focus();
  await page.evaluate(async () => {
    const button = document.activeElement;
    if (!(button instanceof HTMLElement)) throw new Error("No row has focus");
    button.click();
    await new Promise((resolve) => setTimeout(resolve));
    button.dispatchEvent(new KeyboardEvent("keydown", { key: "a", bubbles: true, cancelable: true }));
  });
  await expect(page.getByText("Posted 1,642.18 to Northline Power & Gas")).toBeVisible();
  await expect(drawer(page)).toHaveCount(0);
  await expect(page).toHaveURL(/\/$/);
});

test("the palette finds a bill and opens it", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("ControlOrMeta+k");
  await page.keyboard.type("CG-3527");
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/bills\?bill=/);
  await expect(drawer(page)).toContainText("CG-3527");
});

test("the palette acts on the row you came from", async ({ page }) => {
  await visit(page);
  await row(page, "Northline").focus();
  await page.keyboard.press("ControlOrMeta+k");
  await page.keyboard.type("appr");
  await page.keyboard.press("Enter");
  await expect(page.getByText("Posted 1,642.18 to Northline Power & Gas")).toBeVisible();
});

test("the palette offers no decision when no row is chosen, and says when nothing matches", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("ControlOrMeta+k");
  await expect(page.getByRole("option", { name: "Bills" })).toBeVisible();
  await expect(page.getByRole("option", { name: "Approve" })).toHaveCount(0);
  await page.keyboard.type("zzzz");
  await expect(page.getByText("Nothing matches")).toBeVisible();
});

test("numbers move between screens and ? lists the keys", async ({ page }) => {
  await visit(page);
  await page.keyboard.press("2");
  await expect(page.getByRole("heading", { name: "Ledger", level: 1 })).toBeVisible();
  await page.keyboard.press("3");
  await expect(page.getByRole("heading", { name: "Bills", level: 1 })).toBeVisible();
  await page.keyboard.press("?");
  await expect(page.getByRole("dialog", { name: "Keyboard shortcuts" })).toContainText("Queue");
});

test("Back closes the drawer and stays on the screen", async ({ page }) => {
  await visit(page);
  await openRow(page, "Meridian");
  await page.goBack();
  await expect(drawer(page)).toHaveCount(0);
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole("heading", { name: "Queue", level: 1 })).toBeVisible();
});

test("a posted entry is reversed from the ledger, once", async ({ page }) => {
  await visit(page, "/ledger");
  await row(page, "Loom Hosting, bill LH-57951").click();
  await page.getByRole("button", { name: "Open entry" }).click();
  await drawer(page).getByRole("button", { name: "Reverse" }).click();
  await drawer(page).getByRole("button", { name: "Reverse entry" }).click();
  await expect(page.getByText(/Entry \d+ reverses entry \d+/)).toBeVisible();
  await expect(drawer(page)).toContainText("Reverses");
});
