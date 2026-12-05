// Every call to the server. A 401 means the session ended: the app is told so it can show sign-in.

import type { Journals, PageView, Place, SearchHit, Sidebar } from '../shared/types.ts'

export class ApiError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

let onSignedOut = () => {}
export function setOnSignedOut(fn: () => void): void {
  onSignedOut = fn
}

async function call<T>(method: string, path: string, body?: unknown): Promise<T> {
  const res = await fetch(path, {
    method,
    credentials: 'same-origin',
    cache: 'no-store',
    headers: method === 'GET' ? {} : { 'Content-Type': 'application/json', 'X-Grimoire': '1' },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
  if (res.status === 401 && !path.startsWith('/api/auth/')) onSignedOut()
  const data = (await res.json().catch(() => ({}))) as { error?: string }
  if (!res.ok) throw new ApiError(res.status, data.error ?? `the server answered ${res.status}`)
  return data as T
}

const q = encodeURIComponent

export const api = {
  session: () => call<{ signedIn: boolean }>('GET', '/api/auth/session'),
  loginOptions: () => call<never>('POST', '/api/auth/login/options', {}),
  loginVerify: (response: unknown) => call<{ ok: true }>('POST', '/api/auth/login/verify', response),
  logout: () => call<{ ok: true }>('POST', '/api/auth/logout', {}),
  journals: (before?: string) => call<Journals>('GET', `/api/journals${before ? `?before=${q(before)}` : ''}`),
  page: (title: string) => call<PageView>('GET', `/api/page?title=${q(title)}`),
  search: (query: string) => call<SearchHit[]>('GET', `/api/search?q=${q(query)}`),
  sidebar: () => call<Sidebar>('GET', '/api/sidebar'),
  titles: () => call<string[]>('GET', '/api/titles'),
  insert: (place: Place, text: string) => call<{ id: string }>('POST', '/api/blocks', { ...place, text }),
  edit: (id: string, text: string) => call<{ ok: true }>('PATCH', `/api/blocks/${id}`, { text }),
  move: (id: string, place: Place) => call<{ ok: true }>('POST', `/api/blocks/${id}/move`, place),
  remove: (id: string) => call<{ ok: true }>('DELETE', `/api/blocks/${id}`),
  favorite: (title: string, on: boolean) => call<{ ok: true }>('POST', '/api/favorite', { title, on }),
}
