// Starts the web view against a throwaway graph for the Playwright checks. Never touches a real graph.
// The graph and the passkey file are deleted when the process exits.
import { rmSync } from 'node:fs'
import { join } from 'node:path'
import { GRIM_BIN, makeTestGraph } from '../src/server/testGraph.ts'

const { dir } = await makeTestGraph()
Object.assign(process.env, {
  GRIMOIRE_GRAPH: dir,
  GRIM_BIN,
  GRIMOIRE_WEB_DATA: join(dir, 'web-data'),
  PORT: '18797',
  ENROLL_PORT: '18798',
  GRIMOIRE_WEB_RP_ID: 'localhost',
  GRIMOIRE_WEB_ORIGIN: 'http://localhost:18797',
  GRIMOIRE_WEB_ENROLL_ORIGIN: 'http://localhost:18798',
})
for (const sig of ['exit', 'SIGINT', 'SIGTERM'] as const)
  process.on(sig, () => {
    rmSync(dir, { recursive: true, force: true })
    if (sig !== 'exit') process.exit(0)
  })

await import('../src/server/main.ts')
