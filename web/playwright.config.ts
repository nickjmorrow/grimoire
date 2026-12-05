import { defineConfig } from '@playwright/test'

// Browser checks against a local server on a throwaway graph (e2e/serve.ts). Run `pnpm build` first.
// One worker, in order: the checks share the graph and the passkey registered by the first one.
export default defineConfig({
  testDir: 'e2e',
  timeout: 60_000,
  workers: 1,
  use: { baseURL: 'http://localhost:18797', browserName: 'chromium', viewport: { width: 1200, height: 800 } },
  webServer: { command: 'node e2e/serve.ts', url: 'http://localhost:18797/api/auth/session', timeout: 120_000, reuseExistingServer: false },
})
