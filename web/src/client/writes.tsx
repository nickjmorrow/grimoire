// Every change goes through one queue, so writes reach the server in the order they were made.
// When the queue empties, everything on screen is refetched from the server.

import { useQueryClient } from '@tanstack/react-query'
import { createContext, type ReactNode, useCallback, useContext, useMemo, useRef, useState } from 'react'

type Writes = { run<T>(fn: () => Promise<T>): Promise<T>; pending: number; error: string | null; clearError(): void }

const WritesContext = createContext<Writes | null>(null)

export function WritesProvider({ children }: { children: ReactNode }) {
  const client = useQueryClient()
  const tail = useRef<Promise<unknown>>(Promise.resolve())
  const count = useRef(0)
  const [pending, setPending] = useState(0)
  const [error, setError] = useState<string | null>(null)

  const run = useCallback(
    <T,>(fn: () => Promise<T>): Promise<T> => {
      setPending(++count.current)
      const result = tail.current.then(fn)
      tail.current = result
        .catch((err: Error) => setError(err.message))
        .then(async () => {
          if (--count.current === 0) await client.invalidateQueries()
          setPending(count.current)
        })
      return result
    },
    [client],
  )
  const value = useMemo(() => ({ run, pending, error, clearError: () => setError(null) }), [run, pending, error])
  return <WritesContext.Provider value={value}>{children}</WritesContext.Provider>
}

export function useWrites(): Writes {
  const w = useContext(WritesContext)
  if (!w) throw new Error('useWrites outside WritesProvider')
  return w
}
