import { defineConfig } from 'vitest/config'

// Server tests seed a throwaway graph through this checkout's release `grim` (scripts/check builds it).
// Client test files start with `// @vitest-environment jsdom`.
export default defineConfig({
  test: { globals: true, testTimeout: 30_000, hookTimeout: 60_000, include: ['src/**/*.test.ts', 'src/**/*.test.tsx'] },
})
