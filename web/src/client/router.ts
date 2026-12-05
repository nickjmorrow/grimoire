// A tiny history router: "/" is journals, "/page/<title>" a page, "/search?q=" search results.

import { useSyncExternalStore } from 'react'

export type Route = { name: 'journals' } | { name: 'page'; title: string } | { name: 'search'; query: string }

export function parseRoute(pathname: string, search: string): Route {
  if (pathname.startsWith('/page/')) {
    try {
      const title = decodeURIComponent(pathname.slice('/page/'.length))
      if (title.trim() !== '') return { name: 'page', title }
    } catch {
      // A malformed escape falls through to journals.
    }
  }
  if (pathname === '/search') return { name: 'search', query: new URLSearchParams(search).get('q') ?? '' }
  return { name: 'journals' }
}

export const pagePath = (title: string) => `/page/${encodeURIComponent(title)}`
export const searchPath = (query: string) => `/search?q=${encodeURIComponent(query)}`

const listeners = new Set<() => void>()
const subscribe = (fn: () => void) => {
  listeners.add(fn)
  window.addEventListener('popstate', fn)
  return () => {
    listeners.delete(fn)
    window.removeEventListener('popstate', fn)
  }
}

export function navigate(path: string, opts: { replace?: boolean } = {}): void {
  if (opts.replace) history.replaceState(null, '', path)
  else history.pushState(null, '', path)
  window.scrollTo(0, 0)
  for (const fn of listeners) fn()
}

export function useRoute(): Route {
  const href = useSyncExternalStore(subscribe, () => location.pathname + location.search)
  const [pathname = '/', search = ''] = href.split('?')
  return parseRoute(pathname, search ? `?${search}` : '')
}

/** A journal day the way the apps show it: "Tuesday, October 6, 2026". */
export function longDate(isoDate: string): string {
  return new Intl.DateTimeFormat('en-US', { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric', timeZone: 'UTC' }).format(
    new Date(`${isoDate}T00:00:00Z`),
  )
}
