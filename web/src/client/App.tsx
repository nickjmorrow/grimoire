import { startAuthentication } from '@simplewebauthn/browser'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { api, setOnSignedOut } from './api.ts'
import { Palette, SaveBadge, Sidebar } from './Chrome.tsx'
import { useRoute } from './router.ts'
import { Journals, PageScreen, SearchScreen } from './Screens.tsx'
import { WritesProvider } from './writes.tsx'

function SignIn({ onDone }: { onDone(): void }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const signIn = async () => {
    setBusy(true)
    setError(null)
    try {
      const response = await startAuthentication({ optionsJSON: await api.loginOptions() })
      await api.loginVerify(response)
      onDone()
    } catch (err) {
      setError((err as Error).name === 'NotAllowedError' ? 'Sign-in was cancelled.' : (err as Error).message)
    } finally {
      setBusy(false)
    }
  }
  return (
    <main className="sign-in">
      <h1>Grimoire</h1>
      <button type="button" className="button-primary compact" disabled={busy} onClick={() => void signIn()}>
        {busy ? 'Waiting for your passkey…' : 'Sign in with a passkey'}
      </button>
      {error && <p className="status error">{error}</p>}
    </main>
  )
}

function Shell({ onSignOut }: { onSignOut(): void }) {
  const route = useRoute()
  const [palette, setPalette] = useState(false)
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault()
        setPalette((p) => !p)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])
  return (
    <WritesProvider>
      <div className="shell">
        <Sidebar route={route} onSignOut={onSignOut} onPalette={() => setPalette(true)} />
        <main className="content">
          {route.name === 'journals' && <Journals />}
          {route.name === 'page' && <PageScreen key={route.title} title={route.title} />}
          {route.name === 'search' && <SearchScreen query={route.query} />}
        </main>
        <SaveBadge />
        {palette && <Palette onClose={() => setPalette(false)} />}
      </div>
    </WritesProvider>
  )
}

export function App() {
  const client = useQueryClient()
  const session = useQuery({ queryKey: ['session'], queryFn: api.session })
  // Signing out, or the server ending the session, drops every note held in memory.
  const forget = () => {
    client.removeQueries({ predicate: (q) => q.queryKey[0] !== 'session' })
    client.setQueryData(['session'], { signedIn: false })
  }
  useEffect(() => setOnSignedOut(forget))
  if (session.isPending) return null
  if (session.error) return <p className="status error">Can't reach the server: {session.error.message}</p>
  if (!session.data.signedIn) return <SignIn onDone={() => client.setQueryData(['session'], { signedIn: true })} />
  return <Shell onSignOut={() => void api.logout().finally(forget)} />
}
