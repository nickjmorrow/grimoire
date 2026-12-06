// The passkey page, served only on the private network: add a passkey for this site, or remove one.

import { startRegistration } from '@simplewebauthn/browser'
import { StrictMode, useCallback, useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import type { PasskeyInfo } from '../shared/types.ts'
import { startTheme } from './theme.ts'
import './shared-ui/tokens.css'
import './shared-ui/grimoire.css'
import './theme.css'

async function call<T>(method: string, path: string, body?: unknown): Promise<T> {
  const res = await fetch(path, { method, headers: { 'Content-Type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) })
  const data = (await res.json().catch(() => ({}))) as { error?: string }
  if (!res.ok) throw new Error(data.error ?? `the server answered ${res.status}`)
  return data as T
}

function Enroll() {
  const [passkeys, setPasskeys] = useState<PasskeyInfo[]>([])
  const [name, setName] = useState('')
  const [message, setMessage] = useState<string | null>(null)
  const load = useCallback(() => call<PasskeyInfo[]>('GET', '/enroll/passkeys').then(setPasskeys, (e: Error) => setMessage(e.message)), [])
  useEffect(() => void load(), [load])

  const add = async () => {
    setMessage(null)
    try {
      const response = await startRegistration({ optionsJSON: await call<never>('POST', '/enroll/options', {}) })
      await call('POST', '/enroll/verify', { response, name: name.trim() })
      setName('')
      setMessage('Passkey added.')
      await load()
    } catch (err) {
      setMessage((err as Error).name === 'NotAllowedError' ? 'Cancelled.' : (err as Error).message)
    }
  }
  const remove = async (p: PasskeyInfo) => {
    if (!window.confirm(`Remove the passkey “${p.name}”? It will no longer sign in.`)) return
    await call('DELETE', `/enroll/passkeys/${encodeURIComponent(p.id)}`)
    await load()
  }

  return (
    <main className="sign-in enroll">
      <h1>Grimoire passkeys</h1>
      <p className="status">A passkey added here signs in to the web view. This page is only reachable on the private network.</p>
      <ul className="passkeys">
        {passkeys.map((p) => (
          <li key={p.id}>
            <span>
              {p.name} <small>added {new Date(p.createdAt).toLocaleDateString()}</small>
            </span>
            <button type="button" className="link" onClick={() => void remove(p)}>
              Remove
            </button>
          </li>
        ))}
        {passkeys.length === 0 && <li className="status">No passkeys yet.</li>}
      </ul>
      <input className="field" aria-label="Name for this passkey" placeholder="Name, e.g. phone" value={name} onChange={(e) => setName(e.target.value)} />
      <button type="button" className="button-primary compact" onClick={() => void add()}>
        Add a passkey
      </button>
      {message && <p className="status">{message}</p>}
    </main>
  )
}

startTheme()
createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <Enroll />
  </StrictMode>,
)
