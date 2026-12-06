// What sits around the content: the sidebar, the page-jump palette (Cmd-K or Ctrl-K), and the save indicator.

import { useQuery } from '@tanstack/react-query'
import { type MouseEvent, useEffect, useMemo, useRef, useState } from 'react'
import type { Page } from '../shared/types.ts'
import { api } from './api.ts'
import { longDate, navigate, pagePath, type Route, searchPath } from './router.ts'
import { useWrites } from './writes.tsx'

const PALETTE_ROWS = 12

// Line icons for the sidebar rows, drawn in the row's text color (as the design's SF Symbols are).
const ICONS = {
  calendar: 'M4 6.5h16M7.5 3v3M16.5 3v3M5.5 4.5h13a1.5 1.5 0 0 1 1.5 1.5v12.5a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 18.5V6a1.5 1.5 0 0 1 1.5-1.5Z',
  command:
    'M9 9V6.5A2.5 2.5 0 1 0 6.5 9H9Zm0 0h6m-6 0v6m6-6V6.5A2.5 2.5 0 1 1 17.5 9H15Zm0 0v6m0 0h-6m6 0v2.5a2.5 2.5 0 1 0 2.5-2.5H15Zm-6 0v2.5A2.5 2.5 0 1 1 6.5 15H9Z',
  star: 'm12 3.5 2.6 5.3 5.9.9-4.25 4.1 1 5.8L12 16.9l-5.25 2.7 1-5.8L3.5 9.7l5.9-.9L12 3.5Z',
  page: 'M14 3.5H7A1.5 1.5 0 0 0 5.5 5v14A1.5 1.5 0 0 0 7 20.5h10a1.5 1.5 0 0 0 1.5-1.5V8L14 3.5Zm0 0V8h4.5',
}
const Icon = ({ name }: { name: keyof typeof ICONS }) => (
  <svg className="icon" viewBox="0 0 24 24" aria-hidden="true">
    <path d={ICONS[name]} />
  </svg>
)

const go = (path: string) => (e: MouseEvent) => {
  if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return
  e.preventDefault()
  navigate(path)
}

export function Sidebar({ route, onSignOut, onPalette }: { route: Route; onSignOut(): void; onPalette(): void }) {
  const q = useQuery({ queryKey: ['sidebar'], queryFn: api.sidebar })
  const [search, setSearch] = useState(route.name === 'search' ? route.query : '')
  const current = route.name === 'page' ? route.title.toLowerCase() : null
  const list = (label: string, pages: Page[], icon: keyof typeof ICONS) =>
    pages.length > 0 && (
      <nav aria-label={label}>
        <h3 className="section-label role-label">{label}</h3>
        {pages.map((p) => (
          <a key={p.id} href={pagePath(p.title)} className={p.title.toLowerCase() === current ? 'current' : ''} onClick={go(pagePath(p.title))}>
            <Icon name={icon} />
            {p.journalDate ? longDate(p.journalDate) : p.title}
          </a>
        ))}
      </nav>
    )
  return (
    <aside className="sidebar">
      <div className="brand role-headline">Grimoire</div>
      <form
        role="search"
        onSubmit={(e) => {
          e.preventDefault()
          if (search.trim() !== '') navigate(searchPath(search.trim()))
        }}
      >
        <input type="search" className="field" aria-label="Search" placeholder="Search" value={search} onChange={(e) => setSearch(e.target.value)} />
      </form>
      <nav aria-label="Main">
        <a href="/" className={route.name === 'journals' ? 'current' : ''} onClick={go('/')}>
          <Icon name="calendar" />
          Journals
        </a>
        <button type="button" className="link" onClick={onPalette}>
          <Icon name="command" />
          Go to page… <kbd>⌘K</kbd>
        </button>
      </nav>
      {list('Favorites', q.data?.favorites ?? [], 'star')}
      {list('Recent', q.data?.recents ?? [], 'page')}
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
      <div className="palette card rows" role="dialog" aria-label="Go to page">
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
      <button type="button" className="save-badge chip danger" onClick={clearError} title="Dismiss">
        Couldn't save: {error}
      </button>
    )
  return pending > 0 ? (
    <span className="save-badge status-toast" role="status">
      Saving…
    </span>
  ) : null
}
