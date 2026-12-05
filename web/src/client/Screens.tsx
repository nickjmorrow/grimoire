// The three things the content column can show: the journals scroll, a page, and search results.

import { useInfiniteQuery, useQuery } from '@tanstack/react-query'
import { useEffect, useRef } from 'react'
import type { Block, Reference } from '../shared/types.ts'
import { api } from './api.ts'
import { BlockText, Snippet } from './Inline.tsx'
import { Outline } from './Outline.tsx'
import { longDate, navigate, pagePath } from './router.ts'
import { useWrites } from './writes.tsx'

function Status({ loading, error }: { loading: boolean; error: Error | null }) {
  if (error) return <p className="status error">Couldn't load this: {error.message}</p>
  return loading ? <p className="status">Loading…</p> : null
}

function TitleLink({ title, className, label }: { title: string; className?: string; label?: string }) {
  return (
    <a
      href={pagePath(title)}
      className={className}
      onClick={(e) => {
        if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return
        e.preventDefault()
        navigate(pagePath(title))
      }}
    >
      {label ?? title}
    </a>
  )
}

export function Journals() {
  const q = useInfiniteQuery({
    queryKey: ['journals'],
    queryFn: ({ pageParam }) => api.journals(pageParam),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (last) => (last.more ? last.days.at(-1)?.date : undefined),
  })
  const more = useRef<HTMLButtonElement>(null)
  const { hasNextPage, isFetchingNextPage, fetchNextPage } = q
  useEffect(() => {
    const el = more.current
    if (!el || !hasNextPage) return
    const seen = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting) && !isFetchingNextPage) void fetchNextPage()
    })
    seen.observe(el)
    return () => seen.disconnect()
  }, [hasNextPage, isFetchingNextPage, fetchNextPage])

  const days = q.data?.pages.flatMap((p) => p.days) ?? []
  return (
    <div className="journals">
      <Status loading={q.isPending} error={q.error} />
      {days.map((day) => (
        <section className="day card roomy" key={day.date}>
          <h2 className="page-title">
            <TitleLink title={day.title} label={longDate(day.date)} />
          </h2>
          <Outline blocks={day.blocks} target={day.date} />
        </section>
      ))}
      {hasNextPage && (
        <button type="button" className="more button-secondary compact" ref={more} onClick={() => void fetchNextPage()}>
          {isFetchingNextPage ? 'Loading…' : 'Older days'}
        </button>
      )}
    </div>
  )
}

function ReadOnlyBlocks({ blocks }: { blocks: Block[] }) {
  return (
    <ul className="outline read-only">
      {blocks.map((b) => (
        <li className="block" key={b.id}>
          <div className="block-row edit-highlight">
            <span className="bullet" />
            <div className="text">
              <BlockText block={b} />
            </div>
          </div>
        </li>
      ))}
    </ul>
  )
}

function References({ refs }: { refs: Reference[] }) {
  if (refs.length === 0) return null
  const count = refs.reduce((n, r) => n + r.blocks.length, 0)
  return (
    <section className="references">
      <h3 className="section-label role-label">
        {count} linked reference{count === 1 ? '' : 's'}
      </h3>
      {refs.map((r) => (
        <div className="reference card" key={r.page.id}>
          <TitleLink title={r.page.title} label={r.page.journalDate ? longDate(r.page.journalDate) : undefined} className="reference-source role-footnote" />
          <ReadOnlyBlocks blocks={r.blocks} />
        </div>
      ))}
    </section>
  )
}

export function PageScreen({ title }: { title: string }) {
  const writes = useWrites()
  const q = useQuery({ queryKey: ['page', title.toLowerCase()], queryFn: () => api.page(title) })
  const view = q.data
  return (
    <article className="page">
      <div className="card roomy">
        <header className="page-header">
          <h1 className="page-title">{view?.page?.journalDate ? longDate(view.page.journalDate) : (view?.title ?? title)}</h1>
          {view?.page && (
            <button
              type="button"
              className={`star role-title-small${view.page.favorite ? ' on' : ''}`}
              aria-pressed={view.page.favorite}
              title={view.page.favorite ? 'Remove from favorites' : 'Add to favorites'}
              onClick={() => void writes.run(() => api.favorite(view.title, !view.page!.favorite))}
            >
              {view.page.favorite ? '★' : '☆'}
            </button>
          )}
        </header>
        <Status loading={q.isPending} error={q.error} />
        {view && <Outline key={view.title} blocks={view.blocks} target={view.title} emptyHint="Nothing here yet. Click to write." />}
      </div>
      {view && <References refs={view.backlinks} />}
    </article>
  )
}

export function SearchScreen({ query }: { query: string }) {
  const q = useQuery({ queryKey: ['search', query], queryFn: () => api.search(query), enabled: query.trim() !== '' })
  const hits = q.data ?? []
  return (
    <article className="page">
      <h1 className="page-title">Search: {query}</h1>
      <Status loading={q.isLoading} error={q.error} />
      {q.data && hits.length === 0 && <p className="status">Nothing matches.</p>}
      <ul className="hits">
        {hits.map((h, i) => (
          <li key={`${h.title}${h.blockId ?? i}`}>
            <TitleLink title={h.title} label={h.journalDate ? longDate(h.journalDate) : undefined} className="reference-source" />
            {h.blockId && (
              <p className="snippet">
                <Snippet text={h.snippet} />
              </p>
            )}
          </li>
        ))}
      </ul>
    </article>
  )
}
