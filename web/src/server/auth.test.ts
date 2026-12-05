import { SESSION_IDLE_MS, SESSION_MAX_MS, Sessions } from './auth.ts'
import { serverConfig } from './config.ts'

describe('sessions', () => {
  it('ends after 30 idle minutes, and activity keeps it alive', () => {
    let now = 0
    const s = new Sessions(() => now)
    const id = s.create()
    now += SESSION_IDLE_MS - 1
    expect(s.check(id)).toBe(true)
    now += SESSION_IDLE_MS - 1
    expect(s.check(id)).toBe(true)
    now += SESSION_IDLE_MS + 1
    expect(s.check(id)).toBe(false)
    expect(s.check(id)).toBe(false)
  })

  it('ends after 8 hours however active', () => {
    let now = 0
    const s = new Sessions(() => now)
    const id = s.create()
    while (now < SESSION_MAX_MS) {
      expect(s.check(id)).toBe(true)
      now += SESSION_IDLE_MS / 2
    }
    now += 1
    expect(s.check(id)).toBe(false)
  })

  it('knows nothing of ended or unknown ids', () => {
    const s = new Sessions()
    const id = s.create()
    s.end(id)
    expect(s.check(id)).toBe(false)
    expect(s.check(undefined)).toBe(false)
    expect(s.create()).not.toBe(s.create())
  })
})

describe('config', () => {
  const env = {
    GRIMOIRE_GRAPH: '/g',
    GRIMOIRE_WEB_RP_ID: 'notes.test',
    GRIMOIRE_WEB_ORIGIN: 'https://notes.test:8443',
    GRIMOIRE_WEB_ENROLL_ORIGIN: 'https://notes.test:9000',
  }
  it('reads the environment', () => {
    expect(serverConfig(env)).toMatchObject({ port: 8795, enrollPort: 8796, graph: '/g', origin: 'https://notes.test:8443' })
  })
  it('says which setting is missing or malformed', () => {
    expect(() => serverConfig({ ...env, GRIMOIRE_GRAPH: '' })).toThrow('GRIMOIRE_GRAPH is not set')
    expect(() => serverConfig({ ...env, GRIMOIRE_WEB_ORIGIN: 'https://notes.test/path' })).toThrow('must be an origin')
    expect(() => serverConfig({ ...env, PORT: 'abc' })).toThrow('PORT must be a port number')
  })
})
