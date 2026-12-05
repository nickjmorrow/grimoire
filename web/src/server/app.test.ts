import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import type { Hono } from 'hono'
import type { Block, Journals, PageView, SearchHit, Sidebar } from '../shared/types.ts'
import { createApp, createEnrollApp } from './app.ts'
import { Passkeys, Sessions } from './auth.ts'
import { Notes } from './notes.ts'
import { makeTestGraph } from './testGraph.ts'

const ORIGIN = 'https://notes.test'
let app: Hono
let enroll: Hono
let cookie: string
let cleanup: () => void
let dir: string

beforeAll(async () => {
  const graph = await makeTestGraph()
  ;({ cleanup, dir } = graph)
  const sessions = new Sessions()
  const passkeys = new Passkeys({ rpId: 'notes.test', origins: [ORIGIN], enrollOrigin: 'https://enroll.test', file: join(dir, 'passkeys.json') })
  app = createApp({ notes: new Notes(graph.grim), passkeys, sessions, origins: [ORIGIN], graph: dir })
  enroll = createEnrollApp({ passkeys, origin: 'https://enroll.test' })
  cookie = `grimoire_session=${sessions.create()}`
})
afterAll(() => cleanup())

const get = (path: string, headers: Record<string, string> = { Cookie: cookie }) => app.request(path, { headers })
const send = (method: string, path: string, body: unknown, headers: Record<string, string> = {}) =>
  app.request(path, {
    method,
    headers: { Cookie: cookie, Origin: ORIGIN, 'X-Grimoire': '1', 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(body),
  })
const page = async (title: string) => (await (await get(`/api/page?title=${encodeURIComponent(title)}`)).json()) as PageView

describe('who gets in', () => {
  it('refuses every data route without a session', async () => {
    for (const path of ['/api/journals', '/api/page?title=Garden', '/api/search?q=rain', '/api/sidebar', '/api/titles', '/api/asset/x'])
      expect((await get(path, {})).status, path).toBe(401)
    expect((await send('POST', '/api/blocks', { page: 'Garden', text: 'x' }, { Cookie: '' })).status).toBe(401)
  })

  it('refuses a made-up session cookie', async () => {
    expect((await get('/api/titles', { Cookie: 'grimoire_session=nope' })).status).toBe(401)
  })

  it('refuses writes from another origin or without the header', async () => {
    expect((await send('POST', '/api/blocks', { page: 'Garden', text: 'x' }, { Origin: 'https://evil.test' })).status).toBe(403)
    expect((await send('POST', '/api/blocks', { page: 'Garden', text: 'x' }, { 'X-Grimoire': '' })).status).toBe(403)
  })

  it('rejects a sign-in that no registered passkey made', async () => {
    const res = await send('POST', '/api/auth/login/verify', { id: 'unknown', response: {} }, { Cookie: '' })
    expect(res.status).toBe(401)
    expect(res.headers.get('set-cookie')).toBeNull()
  })

  it('has no way to register a passkey on the public app', async () => {
    expect((await send('POST', '/enroll/options', {})).status).toBe(404)
    expect((await enroll.request('/enroll/options', { method: 'POST', headers: { Origin: 'https://enroll.test' } })).status).toBe(200)
    expect((await enroll.request('/enroll/options', { method: 'POST', headers: { Origin: ORIGIN } })).status).toBe(403)
  })

  it('signs in with a cookie scripts and other sites cannot use, and says when to slow down', async () => {
    let next: 'ok' | 'too-many' = 'ok'
    const stub = { login: async () => next } as unknown as Passkeys
    const signIn = createApp({ notes: new Notes(async () => null), passkeys: stub, sessions: new Sessions(), origins: [ORIGIN], graph: dir })
    const verify = () =>
      signIn.request('/api/auth/login/verify', {
        method: 'POST',
        headers: { Origin: ORIGIN, 'X-Grimoire': '1', 'Content-Type': 'application/json' },
        body: '{}',
      })
    const cookie = (await verify()).headers.get('set-cookie') ?? ''
    expect(cookie).toMatch(/^grimoire_session=[\w-]{43};/)
    for (const flag of ['HttpOnly', 'Secure', 'SameSite=Strict', 'Path=/', 'Max-Age=28800']) expect(cookie).toContain(flag)
    next = 'too-many'
    const limited = await verify()
    expect(limited.status).toBe(429)
    expect(limited.headers.get('set-cookie')).toBeNull()
  })

  it('refuses an oversized request without reading it', async () => {
    const res = await send('POST', '/api/auth/login/verify', { pad: 'x'.repeat(2 * 1024 * 1024) }, { Cookie: '' })
    expect(res.status).toBe(413)
  })

  it('tells browsers to keep nothing', async () => {
    const res = await get('/api/titles')
    expect(res.headers.get('cache-control')).toBe('no-store')
    expect(res.headers.get('content-security-policy')).toContain("default-src 'self'")
  })
})

describe('reading', () => {
  it('returns a page with parsed blocks and what links to it', async () => {
    const garden = await page('garden')
    expect(garden.title).toBe('Garden')
    expect(garden.blocks.map((b) => b.text)).toEqual(['Beds', 'Tools\nkind:: shed'])
    const todo = garden.blocks[0]!.children![0]!
    expect(todo.task).toBe('TODO')
    expect(todo.spans.map((s) => [s.kind, s.name])).toEqual([
      ['text', undefined],
      ['link', 'Tomatoes'],
      ['text', undefined],
      ['tag', 'chores'],
    ])
    expect(garden.blocks[1]!.properties).toEqual([{ key: 'kind', value: 'shed' }])
    expect(garden.backlinks.map((r) => r.page.title)).toEqual(['2026-01-04 Sunday'])
  })

  it('returns an unwritten title as an empty page, not an error', async () => {
    expect(await page('Nothing Here')).toEqual({ title: 'Nothing Here', page: null, blocks: [], backlinks: [] })
  })

  it('lists journals newest first, starting with today even when empty', async () => {
    const first = (await (await get('/api/journals')).json()) as Journals
    expect(first.days[0]!.blocks).toEqual([])
    expect(first.days.slice(1).map((d) => d.date)).toEqual(['2026-01-05', '2026-01-04'])
    expect(first.more).toBe(false)
    const older = (await (await get('/api/journals?before=2026-01-05')).json()) as Journals
    expect(older.days.map((d) => d.title)).toEqual(['2026-01-04 Sunday'])
    expect((await get('/api/journals?before=1%27--')).status).toBe(400)
  })

  it('searches, and names the page each hit is on', async () => {
    const hits = (await (await get('/api/search?q=compost')).json()) as SearchHit[]
    expect(hits.map((h) => [h.title, h.journalDate])).toEqual([['Garden', null]])
    const day = (await (await get('/api/search?q=rain')).json()) as SearchHit[]
    expect(day.map((h) => h.journalDate)).toEqual(['2026-01-05'])
  })

  it('lists favorites, recents and titles', async () => {
    const side = (await (await get('/api/sidebar')).json()) as Sidebar
    expect(side.favorites.map((p) => p.title)).toEqual(['Garden'])
    expect(side.recents.length).toBeGreaterThan(0)
    expect((await (await get('/api/titles')).json()) as string[]).toContain('Tomatoes')
  })

  it('serves a graph asset only by its hashed name', async () => {
    const name = `${'a'.repeat(64)}.png`
    mkdirSync(join(dir, 'assets'), { recursive: true })
    writeFileSync(join(dir, 'assets', name), 'png-bytes')
    const res = await get(`/api/asset/${name}`)
    expect(res.status).toBe(200)
    expect(res.headers.get('content-type')).toBe('image/png')
    expect((await get('/api/asset/..%2Fgraph.sqlite')).status).toBe(404)
  })
})

describe('writing', () => {
  const texts = (blocks: Block[]) => blocks.map((b) => b.text)

  it('inserts after a block, under a block and at the end of a page, as the owner', async () => {
    const [beds, tools] = (await page('Garden')).blocks
    await send('POST', '/api/blocks', { after: beds!.id, text: 'Paths' })
    await send('POST', '/api/blocks', { parent: tools!.id, text: 'Spade' })
    const res = await send('POST', '/api/blocks', { page: 'Garden', text: 'Fence' })
    expect(res.status).toBe(200)
    const garden = await page('Garden')
    expect(texts(garden.blocks)).toEqual(['Beds', 'Paths', 'Tools\nkind:: shed', 'Fence'])
    expect(texts(garden.blocks[2]!.children!)).toEqual(['Spade'])
    expect(garden.blocks[1]!.author).toBe('me')
  })

  it('keeps a multi-line block whole, even when a later line looks like a bullet', async () => {
    await send('POST', '/api/blocks', { page: 'Lists', text: 'Shopping\n- not a new block\n-dash' })
    expect(texts((await page('Lists')).blocks)).toEqual(['Shopping\n- not a new block\n-dash'])
  })

  it('creates a journal day by writing to its date', async () => {
    await send('POST', '/api/blocks', { page: '2026-01-06', text: 'Frost' })
    expect((await page('2026-01-06')).title).toBe('2026-01-06 Tuesday')
  })

  it('edits, moves and deletes', async () => {
    const before = (await page('Tomatoes')).blocks
    await send('PATCH', `/api/blocks/${before[0]!.id}`, { text: 'Planted in June' })
    await send('POST', `/api/blocks/${before[1]!.id}/move`, { parent: before[0]!.id })
    let now = (await page('Tomatoes')).blocks
    expect(texts(now)).toEqual(['Planted in June'])
    expect(texts(now[0]!.children!)).toEqual(['See the `seed` packet'])
    await send('DELETE', `/api/blocks/${before[1]!.id}`, {})
    now = (await page('Tomatoes')).blocks
    expect(now[0]!.children).toBeUndefined()
  })

  it('says what was wrong with a bad write', async () => {
    expect((await send('POST', '/api/blocks', { page: 'Garden', text: '   ' })).status).toBe(400)
    expect((await send('PATCH', '/api/blocks/not-an-id', { text: 'x' })).status).toBe(400)
    expect((await send('PATCH', '/api/blocks/00000000-0000-4000-8000-000000000000', { text: 'x' })).status).toBe(404)
    expect((await send('POST', '/api/blocks', '[]')).status).toBe(400)
  })

  it('reads a title or search that looks like an option as text', async () => {
    expect((await send('POST', '/api/blocks', { page: '--off', text: 'odd title' })).status).toBe(200)
    expect((await send('POST', '/api/favorite', { title: '--off', on: true })).status).toBe(200)
    const side = (await (await get('/api/sidebar')).json()) as Sidebar
    expect(side.favorites.map((p) => p.title)).toContain('--off')
    await send('POST', '/api/favorite', { title: '--off', on: false })
    expect((await get('/api/search?q=--limit')).status).toBe(200)
  })

  it('favorites and unfavorites', async () => {
    await send('POST', '/api/favorite', { title: 'Tomatoes', on: true })
    await send('POST', '/api/favorite', { title: 'Garden', on: false })
    const side = (await (await get('/api/sidebar')).json()) as Sidebar
    expect(side.favorites.map((p) => p.title)).toEqual(['Tomatoes'])
  })
})
