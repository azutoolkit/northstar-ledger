import { defineConfig } from "@playwright/test";

const PORT = 4173;

export default defineConfig({
  testDir: "tests",
  fullyParallel: true,
  workers: 3,
  timeout: 20_000,
  use: { baseURL: `http://localhost:${PORT}`, viewport: { width: 1280, height: 860 } },
  webServer: { command: `npx next start -p ${PORT}`, port: PORT, reuseExistingServer: false },
});
