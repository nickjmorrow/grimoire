// The shapes the server sends and the client draws. Block fields come straight from `grim --json --spans`.

export type Span = { kind: 'text' | 'link' | 'tag' | 'ref'; text: string; name?: string }

export type Block = {
  id: string
  pageId: string
  parentId: string | null
  text: string
  author: string
  spans: Span[]
  properties: { key: string; value: string }[]
  task?: 'TODO' | 'DOING' | 'DONE'
  children?: Block[]
}

export type Page = { id: string; title: string; kind: 'page' | 'journal'; journalDate: string | null; favorite: boolean; updatedAt: number }

export type Reference = { page: Page; blocks: Block[] }

/** A page as shown: `page` is null when nothing has been written under that title yet. */
export type PageView = { title: string; page: Page | null; blocks: Block[]; backlinks: Reference[] }

export type JournalDay = { date: string; title: string; blocks: Block[] }
export type Journals = { days: JournalDay[]; more: boolean }

export type SearchHit = { title: string; journalDate: string | null; blockId: string | null; snippet: string }
export type Sidebar = { favorites: Page[]; recents: Page[] }

/** Where a new or moved block goes: after a sibling, as the last child of a block, or at the end of a page. */
export type Place = { after?: string; parent?: string; page?: string }

export type PasskeyInfo = { id: string; name: string; createdAt: number }
