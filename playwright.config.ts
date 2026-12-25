import { defineConfig } from "@playwright/test";

const PORT = 4173;
const PAGES = 4174;

/** Set when the interface was built for the server. Then a stand-in for Caddy brings the two together, as in production. */
const server = process.env.NORTHSTAR_API_URL;
const pages = (port: number) => ({ command: `npx next start -p ${port}`, port, reuseExistingServer: false });

export default defineConfig({
  testDir: "tests",
  testMatch: "**/*.spec.ts",
  fullyParallel: true,
  workers: 3,
  timeout: 20_000,
  use: { baseURL: `http://localhost:${PORT}`, viewport: { width: 1280, height: 860 } },
  webServer: server
    ? [pages(PAGES), { command: `node tests/front-door.mjs ${PORT} ${server} http://127.0.0.1:${PAGES}`, port: PORT, reuseExistingServer: false }]
    : pages(PORT),
});
