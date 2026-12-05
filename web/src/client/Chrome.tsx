// What sits around the content: the sidebar, the page-jump palette (Cmd-K or Ctrl-K), and the save indicator.

import { useQuery } from '@tanstack/react-query'
import { type MouseEvent, useEffect, useMemo, useRef, useState } from 'react'
import type { Page } from '../shared/types.ts'
import { api } from './api.ts'
import { longDate, navigate, pagePath, type Route, searchPath } from './router.ts'
import { useWrites } from './writes.tsx'

const PALETTE_ROWS = 12

const go = (path: string) => (e: MouseEvent) => {
  if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return
  e.preventDefault()
  navigate(path)
}

export function Sidebar({ route, onSignOut, onPalette }: { route: Route; onSignOut(): void; onPalette(): void }) {
  const q = useQuery({ queryKey: ['sidebar'], queryFn: api.sidebar })
  const [search, setSearch] = useState(route.name === 'search' ? route.query : '')
  const current = route.name === 'page' ? route.title.toLowerCase() : null
  const list = (label: string, pages: Page[]) =>
    pages.length > 0 && (
      <nav aria-label={label}>
        <h3 className="section-label role-label">{label}</h3>
        {pages.map((p) => (
          <a key={p.id} href={pagePath(p.title)} className={p.title.toLowerCase() === current ? 'current' : ''} onClick={go(pagePath(p.title))}>
            {p.journalDate ? longDate(p.journalDate) : p.title}
          </a>
        ))}
      </nav>
    )
  return (
    <aside className="sidebar">
      <div className="brand">Grimoire</div>
      <form
        role="search"
        onSubmit={(e) => {
          e.preventDefault()
          if (search.trim() !== '') navigate(searchPath(search.trim()))
        }}
      >
        <input type="search" aria-label="Search" placeholder="Search" value={search} onChange={(e) => setSearch(e.target.value)} />
      </form>
      <nav aria-label="Main">
        <a href="/" className={route.name === 'journals' ? 'current' : ''} onClick={go('/')}>
          Journals
        </a>
        <button type="button" className="link" onClick={onPalette}>
          Go to page… <kbd>⌘K</kbd>
        </button>
      </nav>
      {list('Favorites', q.data?.favorites ?? [])}
      {list('Recent', q.data?.recents ?? [])}
      <button type="button" className="link sign-out" onClick={onSignOut}>
        Sign out
      </button>
    </aside>
  )
}

/** Titles containing every word typed, titles that start with the query first. */
export function matchTitles(titles: string[], query: string, limit = PALETTE_ROWS): string[] {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean)
  if (words.length === 0) return titles.slice(0, limit)
  const whole = query.trim().toLowerCase()
  const hits = titles.filter((t) => words.every((w) => t.toLowerCase().includes(w)))
  const rank = (t: string) => (t.toLowerCase() === whole ? 0 : t.toLowerCase().startsWith(whole) ? 1 : 2)
  return hits.sort((a, b) => rank(a) - rank(b)).slice(0, limit)
}

export function Palette({ onClose }: { onClose(): void }) {
  const q = useQuery({ queryKey: ['titles'], queryFn: api.titles })
  const [query, setQuery] = useState('')
  const [picked, setPicked] = useState(0)
  const input = useRef<HTMLInputElement>(null)
  useEffect(() => input.current?.focus(), [])
  const rows = useMemo(() => {
    const found = matchTitles(q.data ?? [], query)
    const typed = query.trim()
    const exact = found.some((t) => t.toLowerCase() === typed.toLowerCase())
    return typed !== '' && !exact ? [...found, typed] : found
  }, [q.data, query])
  const isNew = (i: number) => i === rows.length - 1 && query.trim() !== '' && !(q.data ?? []).some((t) => t.toLowerCase() === rows[i]!.toLowerCase())
  const open = (title: string | undefined) => {
    if (title === undefined) return
    onClose()
    navigate(pagePath(title))
  }
  return (
    // biome-ignore lint/a11y/noStaticElementInteractions: clicking the dimmed backdrop closes the palette; Escape does the same from the keyboard
    // biome-ignore lint/a11y/useKeyWithClickEvents: as above
    <div
      className="palette-backdrop"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose()
      }}
    >
      <div className="palette" role="dialog" aria-label="Go to page">
        <input
          ref={input}
          aria-label="Page name"
          placeholder="Go to page…"
          value={query}
          onChange={(e) => {
            setQuery(e.target.value)
            setPicked(0)
          }}
          onKeyDown={(e) => {
            if (e.key === 'Escape') onClose()
            else if (e.key === 'ArrowDown') e.preventDefault(), setPicked((p) => Math.min(p + 1, rows.length - 1))
            else if (e.key === 'ArrowUp') e.preventDefault(), setPicked((p) => Math.max(p - 1, 0))
            else if (e.key === 'Enter') open(rows[picked])
          }}
        />
        <ul>
          {rows.map((title, i) => (
            <li key={`${title}${isNew(i) ? '+' : ''}`}>
              <button type="button" className={i === picked ? 'picked' : ''} onMouseEnter={() => setPicked(i)} onClick={() => open(title)}>
                {isNew(i) ? `Open new page “${title}”` : title}
              </button>
            </li>
          ))}
        </ul>
      </div>
    </div>
  )
}

export function SaveBadge() {
  const { pending, error, clearError } = useWrites()
  if (error)
    return (
      <button type="button" className="save-badge error" onClick={clearError} title="Dismiss">
        Couldn't save: {error}
      </button>
    )
  return pending > 0 ? <span className="save-badge">Saving…</span> : null
}
