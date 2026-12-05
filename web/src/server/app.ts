// The two HTTP apps. `createApp` is the one published to the internet: everything but the sign-in
// routes needs a session. `createEnrollApp` is published only on the private network and is the
// only place a passkey can be added or removed.

import { createReadStream, existsSync, statSync } from 'node:fs'
import { join } from 'node:path'
import { Readable } from 'node:stream'
import { serveStatic } from '@hono/node-server/serve-static'
import { type Context, Hono } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { deleteCookie, getCookie, setCookie } from 'hono/cookie'
import { type Passkeys, SESSION_MAX_MS, type Sessions } from './auth.ts'
import { GrimError } from './grim.ts'
import { BadRequest, type Notes } from './notes.ts'

const COOKIE = 'grimoire_session'
// The largest block (100,000 characters) as JSON, with room to spare; anything bigger is refused unread.
const MAX_BODY = 1024 * 1024
const ASSET_NAME = /^[a-f0-9]{64}(\.[a-z0-9]{1,5})?$/
const ASSET_TYPES: Record<string, string> = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
  webp: 'image/webp',
  heic: 'image/heic',
  pdf: 'application/pdf',
}

export type AppDeps = {
  notes: Notes
  passkeys: Passkeys
  sessions: Sessions
  /** Origins a write may come from. */
  origins: string[]
  /** The graph folder, for `assets/`. */
  graph: string
  /** The built client; omitted in API tests. */
  clientDir?: string
}

function secure(app: Hono): void {
  app.use('*', bodyLimit({ maxSize: MAX_BODY, onError: (c) => c.json({ error: 'that request is too large' }, 413) }))
  app.use('*', async (c, next) => {
    await next()
    c.header('Content-Security-Policy', "default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
    c.header('X-Content-Type-Options', 'nosniff')
    c.header('X-Frame-Options', 'DENY')
    c.header('Referrer-Policy', 'no-referrer')
    c.header('Cache-Control', 'no-store')
  })
  app.onError((err, c) => {
    if (err instanceof BadRequest) return c.json({ error: err.message }, 400)
    if (err instanceof GrimError && err.code === 2) return c.json({ error: 'not found' }, 404)
    if (err instanceof GrimError && err.code === 3) return c.json({ error: err.message }, 409)
    // Never the message or stack: grim's errors can quote note text, and the log is not the place for it.
    console.error(err instanceof GrimError ? `grim ${err.subcommand} failed (exit ${err.code})` : `${c.req.method} ${c.req.routePath} failed: ${err.name}`)
    return c.json({ error: 'something went wrong on the server' }, 500)
  })
}

function serveClient(app: Hono, clientDir: string | undefined, index: string): void {
  if (!clientDir || !existsSync(clientDir)) return
  app.get('*', serveStatic({ root: clientDir, rewriteRequestPath: (p) => (p === '/' ? `/${index}` : p) }))
  app.get('*', serveStatic({ path: join(clientDir, index) }))
}

const json = async (c: Context): Promise<Record<string, unknown>> => {
  const body = await c.req.json().catch(() => null)
  if (body === null || typeof body !== 'object' || Array.isArray(body)) throw new BadRequest('expected a JSON object')
  return body as Record<string, unknown>
}

export function createApp(deps: AppDeps): Hono {
  const { notes, passkeys, sessions } = deps
  const app = new Hono()
  secure(app)

  // A write must come from our own page: right origin, plus a header a plain form can't send.
  app.use('/api/*', async (c, next) => {
    if (c.req.method === 'GET') return next()
    const origin = c.req.header('Origin')
    if (!origin || !deps.origins.includes(origin) || c.req.header('X-Grimoire') !== '1') return c.json({ error: 'forbidden' }, 403)
    return next()
  })

  app.post('/api/auth/login/options', async (c) => c.json(await passkeys.loginOptions()))
  app.post('/api/auth/login/verify', async (c) => {
    const result = await passkeys.login((await json(c)) as never)
    if (result === 'too-many') return c.json({ error: 'too many sign-in attempts; wait a minute' }, 429)
    if (result !== 'ok') return c.json({ error: 'that passkey was not accepted' }, 401)
    setCookie(c, COOKIE, sessions.create(), { httpOnly: true, secure: true, sameSite: 'Strict', path: '/', maxAge: SESSION_MAX_MS / 1000 })
    return c.json({ ok: true })
  })
  app.post('/api/auth/logout', (c) => {
    sessions.end(getCookie(c, COOKIE))
    deleteCookie(c, COOKIE, { path: '/', secure: true })
    return c.json({ ok: true })
  })
  app.get('/api/auth/session', (c) => c.json({ signedIn: sessions.check(getCookie(c, COOKIE)) }))

  app.use('/api/*', async (c, next) => {
    if (c.req.path.startsWith('/api/auth/')) return next()
    if (!sessions.check(getCookie(c, COOKIE))) return c.json({ error: 'sign in first' }, 401)
    return next()
  })

  app.get('/api/journals', async (c) => c.json(await notes.journals(c.req.query('before'))))
  app.get('/api/page', async (c) => c.json(await notes.page(c.req.query('title'))))
  app.get('/api/search', async (c) => c.json(await notes.search(c.req.query('q'))))
  app.get('/api/sidebar', async (c) => c.json(await notes.sidebar()))
  app.get('/api/titles', async (c) => c.json(await notes.titles()))

  app.get('/api/asset/:name', (c) => {
    const name = c.req.param('name')
    const file = join(deps.graph, 'assets', name)
    if (!ASSET_NAME.test(name) || !existsSync(file)) return c.json({ error: 'not found' }, 404)
    const type = ASSET_TYPES[name.split('.')[1] ?? ''] ?? 'application/octet-stream'
    return c.body(Readable.toWeb(createReadStream(file)) as ReadableStream, 200, {
      'Content-Type': type,
      'Content-Length': String(statSync(file).size),
      'Content-Disposition': type.startsWith('image/') ? 'inline' : 'attachment',
    })
  })

  app.post('/api/blocks', async (c) => {
    const { text, after, parent, page } = await json(c)
    return c.json({ id: await notes.insert({ after, parent, page } as never, text) })
  })
  app.patch('/api/blocks/:id', async (c) => {
    await notes.edit(c.req.param('id'), (await json(c)).text)
    return c.json({ ok: true })
  })
  app.post('/api/blocks/:id/move', async (c) => {
    const { after, parent, page } = await json(c)
    await notes.move(c.req.param('id'), { after, parent, page } as never)
    return c.json({ ok: true })
  })
  app.delete('/api/blocks/:id', async (c) => {
    await notes.delete(c.req.param('id'))
    return c.json({ ok: true })
  })
  app.post('/api/favorite', async (c) => {
    const { title, on } = await json(c)
    await notes.favorite(title, on === true)
    return c.json({ ok: true })
  })

  app.all('/api/*', (c) => c.json({ error: 'not found' }, 404))
  serveClient(app, deps.clientDir, 'index.html')
  return app
}

export function createEnrollApp(deps: Pick<AppDeps, 'passkeys' | 'clientDir'> & { origin: string }): Hono {
  const { passkeys } = deps
  const app = new Hono()
  secure(app)
  app.use('/enroll/*', async (c, next) => {
    if (c.req.method !== 'GET' && c.req.header('Origin') !== deps.origin) return c.json({ error: 'forbidden' }, 403)
    return next()
  })
  app.get('/enroll/passkeys', (c) => c.json(passkeys.list()))
  app.post('/enroll/options', async (c) => c.json(await passkeys.registrationOptions()))
  app.post('/enroll/verify', async (c) => {
    const { response, name } = await json(c)
    const ok = await passkeys.register(response as never, typeof name === 'string' ? name : '').catch(() => false)
    return ok ? c.json({ ok: true }) : c.json({ error: 'that passkey could not be registered' }, 400)
  })
  app.delete('/enroll/passkeys/:id', (c) => {
    passkeys.remove(c.req.param('id'))
    return c.json({ ok: true })
  })
  app.all('/enroll/*', (c) => c.json({ error: 'not found' }, 404))
  serveClient(app, deps.clientDir, 'enroll.html')
  return app
}
