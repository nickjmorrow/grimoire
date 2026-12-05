// The outline's rules as plain functions: where a block sits, and what each key asks the server to do.
// The server can place a block after a sibling or as the last child of a block, so every move is put in those terms.

import type { Block, Place } from '../shared/types.ts'

export type Loc = { block: Block; parent: Block | null; prev: Block | null; next: Block | null }

export function locate(blocks: Block[]): Map<string, Loc> {
  const out = new Map<string, Loc>()
  const walk = (list: Block[], parent: Block | null) => {
    list.forEach((block, i) => {
      out.set(block.id, { block, parent, prev: list[i - 1] ?? null, next: list[i + 1] ?? null })
      walk(block.children ?? [], block)
    })
  }
  walk(blocks, null)
  return out
}

export type Move = { id: string; place: Place }

/** Tab: become the last child of the block above. Nothing above at this level means nothing to do. */
export const indent = (loc: Loc): Move | null => (loc.prev ? { id: loc.block.id, place: { parent: loc.prev.id } } : null)

/** Shift-Tab: become the sibling after the parent. */
export const outdent = (loc: Loc): Move | null => (loc.parent ? { id: loc.block.id, place: { after: loc.parent.id } } : null)

/** Move up one among siblings, done by putting the block above after this one. */
export const moveUp = (loc: Loc): Move | null => (loc.prev ? { id: loc.prev.id, place: { after: loc.block.id } } : null)

export const moveDown = (loc: Loc): Move | null => (loc.next ? { id: loc.block.id, place: { after: loc.next.id } } : null)

/** The same Tab and Shift-Tab for a block that isn't saved yet: only where it will go changes. */
export function indentDraft(place: Place): Place {
  return place.after !== undefined ? { parent: place.after } : place
}

export function outdentDraft(place: Place, at: Map<string, Loc>): Place {
  if (place.parent !== undefined) return { after: place.parent }
  const parent = place.after !== undefined ? at.get(place.after)?.parent : null
  return parent ? { after: parent.id } : place
}

/** Block ids top to bottom as shown, skipping what's inside collapsed blocks. */
export function visibleOrder(blocks: Block[], collapsed: ReadonlySet<string>): string[] {
  return blocks.flatMap((b) => [b.id, ...(collapsed.has(b.id) ? [] : visibleOrder(b.children ?? [], collapsed))])
}

/** Clicking a task's checkbox: TODO and DOING become DONE, DONE becomes TODO. */
export function toggleTask(text: string): string {
  if (text.startsWith('DONE ')) return `TODO ${text.slice(5)}`
  if (text.startsWith('TODO ')) return `DONE ${text.slice(5)}`
  if (text.startsWith('DOING ')) return `DONE ${text.slice(6)}`
  return text
}
