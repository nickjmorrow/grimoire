// A throwaway graph for tests, seeded through grim itself. Never touches a real graph.

import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { type Grim, makeGrim } from './grim.ts'

export const GRIM_BIN = process.env.GRIM_BIN || join(import.meta.dirname, '../../../CLI/.build/release/grim')

const SEED: [target: string, markdown: string][] = [
  ['Garden', '- Beds\n  - TODO water the [[Tomatoes]] #chores\n  - Compost\n- Tools\n  kind:: shed'],
  ['Tomatoes', '- Planted in **May**\n- See the `seed` packet'],
  ['2026-01-04', '- Walked to the [[Garden]]'],
  ['2026-01-05', '- Rain all day\n- Read about #chores'],
]

export async function makeTestGraph(): Promise<{ dir: string; grim: Grim; cleanup(): void }> {
  const dir = mkdtempSync(join(tmpdir(), 'grim-web-test-'))
  const grim = makeGrim(GRIM_BIN, dir)
  const cleanup = () => rmSync(dir, { recursive: true, force: true })
  try {
    for (const [target, markdown] of SEED) await grim(['append', target, markdown], { write: true })
    await grim(['favorite', 'Garden'], { write: true })
  } catch (err) {
    cleanup()
    throw err
  }
  return { dir, grim, cleanup }
}
