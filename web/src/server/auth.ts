// Passkeys and sessions. One owner; passkeys live in a private JSON file; sessions live in memory,
// so a restart signs everyone out.

import { randomBytes } from 'node:crypto'
import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { dirname } from 'node:path'
import {
  type AuthenticationResponseJSON,
  generateAuthenticationOptions,
  generateRegistrationOptions,
  type RegistrationResponseJSON,
  verifyAuthenticationResponse,
  verifyRegistrationResponse,
} from '@simplewebauthn/server'
import type { PasskeyInfo } from '../shared/types.ts'

export const SESSION_MAX_MS = 8 * 60 * 60_000
export const SESSION_IDLE_MS = 30 * 60_000
const CHALLENGE_MS = 5 * 60_000
const LOGIN_TRIES_PER_MINUTE = 10
/** Challenges waiting for an answer, at most; asking for more drops the oldest. */
const MAX_PENDING_CHALLENGES = 100

type Stored = { id: string; publicKey: string; counter: number; transports?: string[]; name: string; createdAt: number }

export class Sessions {
  private live = new Map<string, { started: number; seen: number }>()
  private now: () => number
  constructor(now: () => number = Date.now) {
    this.now = now
  }

  create(): string {
    const id = randomBytes(32).toString('base64url')
    this.live.set(id, { started: this.now(), seen: this.now() })
    return id
  }

  /** True while the session is inside both limits; a valid check counts as activity. */
  check(id: string | undefined): boolean {
    const s = id === undefined ? undefined : this.live.get(id)
    if (!s) return false
    const now = this.now()
    if (now - s.started > SESSION_MAX_MS || now - s.seen > SESSION_IDLE_MS) {
      this.live.delete(id!)
      return false
    }
    s.seen = now
    return true
  }

  end(id: string | undefined): void {
    if (id !== undefined) this.live.delete(id)
  }
}

/** Challenges handed out and not yet used; each is good once, for a few minutes. */
class Challenges {
  private pending = new Map<string, number>()
  add(challenge: string): void {
    const now = Date.now()
    for (const [c, at] of this.pending) if (now - at > CHALLENGE_MS) this.pending.delete(c)
    while (this.pending.size >= MAX_PENDING_CHALLENGES) this.pending.delete(this.pending.keys().next().value!)
    this.pending.set(challenge, now)
  }
  take = (challenge: string): boolean => {
    const at = this.pending.get(challenge)
    this.pending.delete(challenge)
    return at !== undefined && Date.now() - at <= CHALLENGE_MS
  }
}

/** `origins`: where sign-in may happen. `enrollOrigin`: the only place a passkey may be registered. */
export type AuthConfig = { rpId: string; origins: string[]; enrollOrigin: string; file: string }

export type LoginResult = 'ok' | 'rejected' | 'too-many'

export class Passkeys {
  private config: AuthConfig
  private challenges = new Challenges()
  private tries: number[] = []
  constructor(config: AuthConfig) {
    this.config = config
  }

  private read(): Stored[] {
    return existsSync(this.config.file) ? (JSON.parse(readFileSync(this.config.file, 'utf8')) as Stored[]) : []
  }

  private write(list: Stored[]): void {
    mkdirSync(dirname(this.config.file), { recursive: true, mode: 0o700 })
    const tmp = `${this.config.file}.tmp`
    writeFileSync(tmp, JSON.stringify(list, null, 2), { mode: 0o600 })
    chmodSync(tmp, 0o600)
    renameSync(tmp, this.config.file)
  }

  list(): PasskeyInfo[] {
    return this.read().map(({ id, name, createdAt }) => ({ id, name, createdAt }))
  }

  remove(id: string): void {
    this.write(this.read().filter((p) => p.id !== id))
  }

  async registrationOptions() {
    const options = await generateRegistrationOptions({
      rpName: 'Grimoire',
      rpID: this.config.rpId,
      userName: 'owner',
      userID: new TextEncoder().encode('owner'),
      attestationType: 'none',
      excludeCredentials: this.read().map((p) => ({ id: p.id })),
      authenticatorSelection: { residentKey: 'required', userVerification: 'required' },
    })
    this.challenges.add(options.challenge)
    return options
  }

  async register(response: RegistrationResponseJSON, name: string): Promise<boolean> {
    const result = await verifyRegistrationResponse({
      response,
      expectedChallenge: this.challenges.take,
      expectedOrigin: this.config.enrollOrigin,
      expectedRPID: this.config.rpId,
      requireUserVerification: true,
    })
    if (!result.verified || !result.registrationInfo) return false
    const { credential } = result.registrationInfo
    this.write([
      ...this.read().filter((p) => p.id !== credential.id),
      {
        id: credential.id,
        publicKey: Buffer.from(credential.publicKey).toString('base64url'),
        counter: credential.counter,
        transports: credential.transports,
        name: name.slice(0, 80) || 'passkey',
        createdAt: Date.now(),
      },
    ])
    return true
  }

  async loginOptions() {
    const options = await generateAuthenticationOptions({ rpID: this.config.rpId, userVerification: 'required', allowCredentials: [] })
    this.challenges.add(options.challenge)
    return options
  }

  /** 'ok' for a valid sign-in by a registered passkey; 'too-many' past the per-minute limit. Never throws. */
  async login(response: AuthenticationResponseJSON): Promise<LoginResult> {
    const now = Date.now()
    this.tries = this.tries.filter((t) => now - t < 60_000)
    if (this.tries.length >= LOGIN_TRIES_PER_MINUTE) return 'too-many'
    this.tries.push(now)
    try {
      const list = this.read()
      const stored = list.find((p) => p.id === response?.id)
      if (!stored) return 'rejected'
      const result = await verifyAuthenticationResponse({
        response,
        expectedChallenge: this.challenges.take,
        expectedOrigin: this.config.origins,
        expectedRPID: this.config.rpId,
        credential: {
          id: stored.id,
          publicKey: new Uint8Array(Buffer.from(stored.publicKey, 'base64url')),
          counter: stored.counter,
          transports: stored.transports as never,
        },
        requireUserVerification: true,
      })
      if (!result.verified) return 'rejected'
      stored.counter = result.authenticationInfo.newCounter
      this.write(list)
      return 'ok'
    } catch {
      return 'rejected'
    }
  }
}
