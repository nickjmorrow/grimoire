// What the web view can ask of a graph, each as one or a few `grim` calls.

import type { Block, JournalDay, Journals, Page, PageView, Place, Reference, SearchHit, Sidebar } from '../shared/types.ts'
import { type Grim, GrimError, opt } from './grim.ts'

/** A request the caller got wrong; the message is safe to show. */
export class BadRequest extends Error {
  override name = 'BadRequest'
}

const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/
const BLOCK_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const JOURNAL_PAGE_SIZE = 7
const RECENTS_SHOWN = 15
const MAX_TEXT = 100_000

type PageOut = { page: Page; blocks: Block[] }

const sqlText = (s: string) => `'${s.replaceAll("'", "''")}'`

function blockId(id: unknown): string {
  if (typeof id !== 'string' || !BLOCK_ID.test(id)) throw new BadRequest('not a block id')
  return id
}

function title(t: unknown): string {
  if (typeof t !== 'string' || t.trim() === '' || t.length > 500 || t.includes('\n')) throw new BadRequest('not a page title')
  return t.trim()
}

function text(t: unknown): string {
  if (typeof t !== 'string' || t.trim() === '') throw new BadRequest('a block needs text')
  if (t.length > MAX_TEXT) throw new BadRequest('that block is too long')
  return t.replaceAll('\r\n', '\n').trim()
}

/** The title Core gives a journal page ("2026-01-05 Monday"), for a day that has no page yet. */
export function journalTitle(isoDate: string): string {
  const weekday = new Intl.DateTimeFormat('en-US', { weekday: 'long', timeZone: 'UTC' }).format(new Date(`${isoDate}T00:00:00Z`))
  return `${isoDate} ${weekday}`
}

export class Notes {
  private grim: Grim
  constructor(grim: Grim) {
    this.grim = grim
  }

  /** The page titled `raw`, with what links to it; an unwritten title comes back empty rather than as an error. */
  async page(raw: unknown): Promise<PageView> {
    const t = title(raw)
    let out: PageOut
    try {
      out = (await this.grim(['page', t])) as PageOut
    } catch (err) {
      if (err instanceof GrimError && err.code === 2) return { title: t, page: null, blocks: [], backlinks: [] }
      throw err
    }
    const backlinks = (await this.grim(['backlinks', out.page.title])) as Reference[]
    return { title: out.page.title, page: out.page, blocks: out.blocks, backlinks }
  }

  /**
   * Journal days with something written, newest first, older than `before` (an ISO date).
   * Without `before` the list starts at today, which is included even when empty.
   */
  async journals(before?: string): Promise<Journals> {
    if (before !== undefined && !ISO_DATE.test(before)) throw new BadRequest('before must be YYYY-MM-DD')
    const days: JournalDay[] = []
    let cutoff = before
    if (cutoff === undefined) {
      const today = (await this.grim(['today'])) as { page: Page | null; date?: string; blocks: Block[] }
      const date = today.page?.journalDate ?? today.date!
      days.push({ date, title: today.page?.title ?? journalTitle(date), blocks: today.blocks })
      cutoff = date
    }
    const rows = (await this.grim([
      'query',
      `SELECT journal_date AS date FROM pages WHERE kind = 'journal' AND journal_date < ${sqlText(cutoff)}
       AND EXISTS (SELECT 1 FROM blocks WHERE page_id = pages.id) ORDER BY journal_date DESC LIMIT ${JOURNAL_PAGE_SIZE + 1}`,
    ])) as { date: string }[]
    const more = rows.length > JOURNAL_PAGE_SIZE
    const wanted = rows.slice(0, JOURNAL_PAGE_SIZE)
    const loaded = await Promise.all(wanted.map((r) => this.grim(['journal', r.date]) as Promise<PageOut>))
    for (const [i, out] of loaded.entries()) days.push({ date: wanted[i]!.date, title: out.page.title, blocks: out.blocks })
    return { days, more }
  }

  async search(q: unknown): Promise<SearchHit[]> {
    if (typeof q !== 'string' || q.trim() === '') return []
    const hits = (await this.grim(['search', q.slice(0, 200), opt('--limit', '40')])) as { pageId: string; blockId: string | null; snippet: string }[]
    if (hits.length === 0) return []
    const ids = [...new Set(hits.map((h) => h.pageId))]
    const pages = (await this.grim(['query', `SELECT id, title, journal_date AS journalDate FROM pages WHERE id IN (${ids.map(sqlText).join(',')})`])) as {
      id: string
      title: string
      journalDate: string | null
    }[]
    const byId = new Map(pages.map((p) => [p.id, p]))
    return hits.flatMap((h) => {
      const p = byId.get(h.pageId)
      return p ? [{ title: p.title, journalDate: p.journalDate ?? null, blockId: h.blockId, snippet: h.snippet }] : []
    })
  }

  async sidebar(): Promise<Sidebar> {
    const [favorites, recents] = await Promise.all([this.grim(['favorites']), this.grim(['recent', opt('--limit', String(RECENTS_SHOWN))])])
    return { favorites: favorites as Page[], recents: recents as Page[] }
  }

  /** Every page title, most recently changed first. */
  async titles(): Promise<string[]> {
    const rows = (await this.grim(['query', 'SELECT title FROM pages ORDER BY updated_at DESC'])) as { title: string }[]
    return rows.map((r) => r.title)
  }

  /** Add one block and return its id. A page that doesn't exist yet (or a journal day) is created by the write. */
  async insert(place: Place, raw: unknown): Promise<string> {
    const body = text(raw)
    const [first, ...rest] = body.split('\n')
    const bullet = `- ${first}`
    let out: { blockIds: string[] }
    if (place.after !== undefined) out = (await this.grim(['insert', opt('--after', blockId(place.after)), bullet], { write: true })) as typeof out
    else if (place.parent !== undefined) out = (await this.grim(['insert', opt('--parent', blockId(place.parent)), bullet], { write: true })) as typeof out
    else out = (await this.grim(['append', title(place.page), bullet], { write: true })) as typeof out
    const id = out.blockIds[0]!
    // Later lines go in by edit: as Markdown, a line starting with "- " would be read as another block.
    if (rest.length > 0) await this.grim(['edit', id, body], { write: true })
    return id
  }

  async edit(id: unknown, raw: unknown): Promise<void> {
    await this.grim(['edit', blockId(id), text(raw)], { write: true })
  }

  async move(id: unknown, place: Place): Promise<void> {
    const where =
      place.after !== undefined
        ? [opt('--after', blockId(place.after))]
        : place.parent !== undefined
          ? [opt('--parent', blockId(place.parent))]
          : [opt('--page', title(place.page))]
    await this.grim(['move', blockId(id), ...where], { write: true })
  }

  async delete(id: unknown): Promise<void> {
    await this.grim(['delete', blockId(id)], { write: true })
  }

  async favorite(raw: unknown, on: boolean): Promise<void> {
    await this.grim(['favorite', title(raw), ...(on ? [] : [opt('--off')])], { write: true })
  }
}
