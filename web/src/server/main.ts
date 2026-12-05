// Starts both listeners on 127.0.0.1; the host's proxy decides who can reach each.

import { join } from 'node:path'
import { serve } from '@hono/node-server'
import { createApp, createEnrollApp } from './app.ts'
import { Passkeys, Sessions } from './auth.ts'
import { type Config, serverConfig } from './config.ts'
import { makeGrim } from './grim.ts'
import { Notes } from './notes.ts'

function config(): Config {
  try {
    return serverConfig(process.env)
  } catch (err) {
    console.error(`grimoire-web: ${(err as Error).message}`)
    process.exit(1)
  }
}

const cfg = config()
const clientDir = join(import.meta.dirname, '../../dist/client')
const passkeys = new Passkeys({
  rpId: cfg.rpId,
  origins: [cfg.origin, cfg.enrollOrigin],
  enrollOrigin: cfg.enrollOrigin,
  file: join(cfg.dataDir, 'passkeys.json'),
})
const app = createApp({
  notes: new Notes(makeGrim(cfg.grimBin, cfg.graph)),
  passkeys,
  sessions: new Sessions(),
  origins: [cfg.origin],
  graph: cfg.graph,
  clientDir,
})
const enroll = createEnrollApp({ passkeys, clientDir, origin: cfg.enrollOrigin })

serve({ fetch: app.fetch, hostname: '127.0.0.1', port: cfg.port }, (info) => console.log(`grimoire-web listening on http://127.0.0.1:${info.port}`))
serve({ fetch: enroll.fetch, hostname: '127.0.0.1', port: cfg.enrollPort }, (info) => console.log(`grimoire-web enrollment on http://127.0.0.1:${info.port}`))
