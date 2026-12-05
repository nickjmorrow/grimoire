// The only place that runs the `grim` CLI. Every read and write of the graph goes through here.

import { execFile } from 'node:child_process'

export class GrimError extends Error {
  override name = 'GrimError'
  /** grim's exit code: 2 not found, 3 conflict (see `guarded` in the CLI). */
  code: number | null
  /** The subcommand that failed; safe to log, unlike the message, which can quote note text. */
  subcommand: string
  constructor(message: string, code: number | null = null, subcommand = '') {
    super(message)
    this.code = code
    this.subcommand = subcommand
  }
}

/** An option for grim, written by the server; never built from request input alone. */
export type Option = { option: `--${string}`; value?: string }
export type Arg = string | Option
export type Grim = (args: [string, ...Arg[]], opts?: { write?: boolean }) => Promise<unknown>

/** `--name=value` (or a bare flag). Options are sent joined so a value starting with "-" still reaches the option. */
export const opt = (option: Option['option'], value?: string): Option => ({ option, value })

// A plain string is always text, never an option: one starting with "-" gets a leading \u0001, which grim
// strips, so request input (a title of "--off", say) can't be read as an option.
function toArgv(rest: Arg[]): string[] {
  return rest.map((a) => {
    if (typeof a !== 'string') return a.value === undefined ? a.option : `${a.option}=${a.value}`
    return a.startsWith('-') ? `\u0001${a}` : a
  })
}

/**
 * A runner for `grim <subcommand> --graph <graph> --json --spans ...`, returning parsed JSON.
 * Writes are recorded as the owner's (`--author me`). A non-zero exit, a timeout or output
 * that isn't JSON throws GrimError.
 */
export function makeGrim(bin: string, graph: string): Grim {
  return (args, opts = {}) => {
    const [subcommand, ...rest] = args
    const argv = [subcommand, '--graph', graph, '--json', '--spans', ...(opts.write ? ['--author', 'me', '--device', 'web'] : []), ...toArgv(rest)]
    return new Promise((resolve, reject) => {
      execFile(bin, argv, { timeout: 30_000, maxBuffer: 256 * 1024 * 1024 }, (err, stdout, stderr) => {
        if (err) {
          const detail = stderr.trim().replace(/^Error: /, '')
          const message = err.killed ? `grim ${subcommand} timed out` : detail || `grim ${subcommand} failed: ${err.message}`
          reject(new GrimError(message, typeof err.code === 'number' ? err.code : null, subcommand))
          return
        }
        try {
          resolve(stdout.trim() === '' ? null : JSON.parse(stdout))
        } catch {
          reject(new GrimError(`grim ${subcommand} printed something that is not JSON`, null, subcommand))
        }
      })
    })
  }
}
