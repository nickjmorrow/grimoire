// The only place that runs the `grim` CLI. Every read and write of the graph goes through here.

import { execFile } from 'node:child_process'

export class GrimError extends Error {
  override name = 'GrimError'
  /** grim's exit code: 2 not found, 3 conflict (see `guarded` in the CLI). */
  code: number | null
  constructor(message: string, code: number | null = null) {
    super(message)
    this.code = code
  }
}

export type Grim = (args: string[], opts?: { write?: boolean }) => Promise<unknown>

// Options are sent joined (`--page=<value>`) so a value starting with "-" still reaches the option.
// Any other argument starting with "-" is text and gets a leading \u0001, which grim strips,
// so user text is never read as an option.
const OPTIONS = new Set(['--page', '--parent', '--after', '--limit'])
const FLAGS = new Set(['--off'])

function toArgv(rest: string[]): string[] {
  const out: string[] = []
  for (let i = 0; i < rest.length; i++) {
    const a = rest[i]!
    if (OPTIONS.has(a) && i + 1 < rest.length) out.push(`${a}=${rest[++i]}`)
    else if (FLAGS.has(a)) out.push(a)
    else out.push(a.startsWith('-') ? `\u0001${a}` : a)
  }
  return out
}

/**
 * A runner for `grim <subcommand> --graph <graph> --json --spans ...`, returning parsed JSON.
 * Writes are recorded as the owner's (`--author me`). A non-zero exit, a timeout or output
 * that isn't JSON throws GrimError.
 */
export function makeGrim(bin: string, graph: string): Grim {
  return (args, opts = {}) => {
    const [subcommand, ...rest] = args
    if (!subcommand) return Promise.reject(new GrimError('grim: no subcommand'))
    const argv = [subcommand, '--graph', graph, '--json', '--spans', ...(opts.write ? ['--author', 'me', '--device', 'web'] : []), ...toArgv(rest)]
    return new Promise((resolve, reject) => {
      execFile(bin, argv, { timeout: 30_000, maxBuffer: 256 * 1024 * 1024 }, (err, stdout, stderr) => {
        if (err) {
          const detail = stderr.trim().replace(/^Error: /, '')
          const message = err.killed ? `grim ${subcommand} timed out` : detail || `grim ${subcommand} failed: ${err.message}`
          reject(new GrimError(message, typeof err.code === 'number' ? err.code : null))
          return
        }
        try {
          resolve(stdout.trim() === '' ? null : JSON.parse(stdout))
        } catch {
          reject(new GrimError(`grim ${subcommand} printed something that is not JSON`))
        }
      })
    })
  }
}
