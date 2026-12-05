// Settings from the environment. Machine values (graph folder, addresses) are never in the repo.

import { homedir } from 'node:os'
import { join } from 'node:path'

export type Config = {
  port: number
  enrollPort: number
  graph: string
  grimBin: string
  dataDir: string
  rpId: string
  origin: string
  enrollOrigin: string
}

function port(value: string | undefined, fallback: number, name: string): number {
  const n = value === undefined || value === '' ? fallback : Number(value)
  if (!Number.isInteger(n) || n < 1 || n > 65535) throw new Error(`${name} must be a port number, got "${value}"`)
  return n
}

function required(env: NodeJS.ProcessEnv, name: string): string {
  const v = env[name]
  if (!v) throw new Error(`${name} is not set (see .env.example)`)
  return v
}

function origin(env: NodeJS.ProcessEnv, name: string): string {
  const v = required(env, name)
  if (new URL(v).origin !== v) throw new Error(`${name} must be an origin like https://notes.example.com:8443, got "${v}"`)
  return v
}

export function serverConfig(env: NodeJS.ProcessEnv): Config {
  return {
    port: port(env.PORT, 8795, 'PORT'),
    enrollPort: port(env.ENROLL_PORT, 8796, 'ENROLL_PORT'),
    graph: required(env, 'GRIMOIRE_GRAPH'),
    grimBin: env.GRIM_BIN || join(homedir(), '.local/bin/grim'),
    dataDir: env.GRIMOIRE_WEB_DATA || join(homedir(), 'Library/Application Support/GrimoireWeb'),
    rpId: required(env, 'GRIMOIRE_WEB_RP_ID'),
    origin: origin(env, 'GRIMOIRE_WEB_ORIGIN'),
    enrollOrigin: origin(env, 'GRIMOIRE_WEB_ENROLL_ORIGIN'),
  }
}
