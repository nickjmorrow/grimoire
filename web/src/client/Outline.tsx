// The outliner: a page's blocks, editable in place.
// Click a block to edit its raw text. Enter saves and opens a new block below; Tab and Shift-Tab indent and outdent;
// Option-Up and Option-Down move among siblings; Backspace in an emptied block deletes it; Escape cancels.

import { type KeyboardEvent, type ReactNode, useEffect, useMemo, useRef, useState } from 'react'
import type { Block, Place } from '../shared/types.ts'
import { api } from './api.ts'
import { BlockText, headingLevel } from './Inline.tsx'
import { indent, indentDraft, locate, type Move, moveDown, moveUp, outdent, outdentDraft, toggleTask, visibleOrder } from './outlineOps.ts'
import { useWrites } from './writes.tsx'

/** A block being typed that the server doesn't have yet. `sent` are lines already entered and on their way. */
type Draft = { key: number; place: Place; sent: string[]; entered: number; settled: { place: Place; count: number } | null }
type Editing = { id: string } | null

type EditorProps = {
  initial: string
  placeholder?: string
  /** Called as the text changes, for a parent that must survive this editor being redrawn elsewhere. */
  onText?(text: string): void
  /** Enter: keep going with a new block. */
  onEnter(text: string): void
  /** Click away: save and stop. */
  onLeave(text: string): void
  onCancel(): void
  onTab(text: string, back: boolean): void
  onShift(text: string, up: boolean): void
  onStep(text: string, up: boolean): void
  onBackspaceEmpty(): void
}

function Editor(p: EditorProps) {
  const ref = useRef<HTMLTextAreaElement>(null)
  // Once a key has handed the text to the parent, the blur that follows must not hand it over again.
  const handled = useRef(false)
  const grow = () => {
    const el = ref.current
    if (!el) return
    el.style.height = 'auto'
    el.style.height = `${el.scrollHeight}px`
  }
  // biome-ignore lint/correctness/useExhaustiveDependencies: runs once, when the editor opens
  useEffect(() => {
    const el = ref.current!
    el.focus()
    el.setSelectionRange(el.value.length, el.value.length)
    grow()
  }, [])

  const once = (fn: () => void) => {
    handled.current = true
    fn()
    // The parent may keep this editor open (Tab on a draft); let the next key or blur through.
    queueMicrotask(() => {
      handled.current = false
    })
  }

  const onKeyDown = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    const el = e.currentTarget
    const text = el.value
    if (e.nativeEvent.isComposing) return
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault()
      once(() => p.onEnter(text))
    } else if (e.key === 'Escape') {
      e.preventDefault()
      once(p.onCancel)
    } else if (e.key === 'Tab') {
      e.preventDefault()
      once(() => p.onTab(text, e.shiftKey))
    } else if (e.altKey && (e.key === 'ArrowUp' || e.key === 'ArrowDown')) {
      e.preventDefault()
      once(() => p.onShift(text, e.key === 'ArrowUp'))
    } else if (e.key === 'ArrowUp' && !e.shiftKey && el.selectionStart === 0 && el.selectionEnd === 0) {
      e.preventDefault()
      once(() => p.onStep(text, true))
    } else if (e.key === 'ArrowDown' && !e.shiftKey && el.selectionStart === text.length) {
      e.preventDefault()
      once(() => p.onStep(text, false))
    } else if (e.key === 'Backspace' && text === '') {
      e.preventDefault()
      once(p.onBackspaceEmpty)
    }
  }

  return (
    <textarea
      ref={ref}
      className="editor"
      rows={1}
      defaultValue={p.initial}
      placeholder={p.placeholder}
      spellCheck
      onInput={(e) => {
        grow()
        p.onText?.(e.currentTarget.value)
      }}
      onKeyDown={onKeyDown}
      onBlur={(e) => {
        if (!handled.current) p.onLeave(e.currentTarget.value)
      }}
    />
  )
}

/**
 * `blocks` is the page's tree; `target` is what a brand-new top-level block is appended to
 * (a page title, or an ISO date for a journal day, which creates the day's page).
 */
export function Outline({ blocks, target, emptyHint }: { blocks: Block[]; target: string; emptyHint?: string }) {
  const writes = useWrites()
  const at = useMemo(() => locate(blocks), [blocks])
  const [editing, setEditing] = useState<Editing>(null)
  const [draft, setDraft] = useState<Draft | null>(null)
  const [collapsed, setCollapsed] = useState<ReadonlySet<string>>(new Set())
  // Text typed here and not yet confirmed, by block id, shown until the server's version comes back.
  const [typed, setTyped] = useState<ReadonlyMap<string, string>>(new Map())
  const nextKey = useRef(1)
  // Which draft a pending insert belongs to, so a reply for an abandoned draft is ignored.
  const draftKey = useRef(0)
  const insertTail = useRef<Promise<Place>>(Promise.resolve({ page: target }))
  // The draft's unsent text: when the server names the line above, the draft is redrawn under it and must keep this.
  const draftText = useRef('')

  // Fresh data: drop what the server now has, and step the draft past the lines it now shows.
  useEffect(() => {
    if (writes.pending === 0) setTyped((t) => (t.size === 0 ? t : new Map()))
    setDraft((d) => {
      if (!d?.settled) return d
      const anchor = d.settled.place.after
      if (anchor === undefined || !at.has(anchor)) return d
      return { ...d, place: d.settled.place, sent: d.sent.slice(d.settled.count), settled: null }
    })
  }, [at, writes.pending])

  const openDraft = (place: Place) => {
    draftKey.current = nextKey.current++
    insertTail.current = Promise.resolve(place)
    draftText.current = ''
    setEditing(null)
    setDraft({ key: draftKey.current, place, sent: [], entered: 0, settled: null })
  }
  const closeDraft = () => {
    draftKey.current = 0
    setDraft(null)
  }

  const save = (block: Block, text: string) => {
    const next = text.trim()
    if (next === '' || next === block.text) return
    setTyped((t) => new Map(t).set(block.id, next))
    void writes.run(() => api.edit(block.id, next))
  }
  const move = (m: Move | null) => {
    if (m) void writes.run(() => api.move(m.id, m.place))
  }
  const editNeighbour = (id: string, up: boolean) => {
    const order = visibleOrder(blocks, collapsed)
    const next = order[order.indexOf(id) + (up ? -1 : 1)]
    if (next) setEditing({ id: next })
    return next !== undefined
  }

  /** Send a draft's line; the next line will go right after it once the server names it. */
  const send = (text: string) => {
    const key = draftKey.current
    const line = text.trim()
    draftText.current = ''
    setDraft((d) => (d ? { ...d, sent: [...d.sent, line], entered: d.entered + 1 } : d))
    insertTail.current = insertTail.current.then(async (place) => {
      const { id } = await writes.run(() => api.insert(place, line))
      const after: Place = { after: id }
      setDraft((d) => (d && d.key === key ? { ...d, settled: { place: after, count: (d.settled?.count ?? 0) + 1 } } : d))
      return after
    })
    insertTail.current.catch(() => {})
  }

  const blockEditor = (block: Block): ReactNode => {
    const loc = at.get(block.id)!
    return (
      <Editor
        key={block.id}
        initial={typed.get(block.id) ?? block.text}
        onEnter={(text) => {
          save(block, text)
          openDraft({ after: block.id })
        }}
        onLeave={(text) => {
          save(block, text)
          setEditing((e) => (e?.id === block.id ? null : e))
        }}
        onCancel={() => setEditing(null)}
        onTab={(text, back) => {
          save(block, text)
          move(back ? outdent(loc) : indent(loc))
        }}
        onShift={(text, up) => {
          save(block, text)
          move(up ? moveUp(loc) : moveDown(loc))
        }}
        onStep={(text, up) => {
          save(block, text)
          editNeighbour(block.id, up)
        }}
        onBackspaceEmpty={() => {
          if (block.children?.length) return
          if (!editNeighbour(block.id, true)) setEditing(null)
          void writes.run(() => api.remove(block.id))
        }}
      />
    )
  }

  const draftRow = (d: Draft): ReactNode => (
    <li className="block" key={`draft${d.key}`}>
      {d.sent.map((line, i) => (
        <div className="block-row sent" key={`${i}${line}`}>
          <span className="bullet" />
          <div className="text">{line}</div>
        </div>
      ))}
      <div className="block-row edit-highlight editing">
        <span className="bullet" />
        <div className="text">
          <Editor
            key={`${d.key}.${d.entered}`}
            initial={draftText.current}
            onText={(text) => {
              draftText.current = text
            }}
            placeholder={emptyHint}
            onEnter={(text) => (text.trim() === '' ? closeDraft() : send(text))}
            onLeave={(text) => {
              if (text.trim() !== '') send(text)
              closeDraft()
            }}
            onCancel={closeDraft}
            onTab={(_text, back) => {
              if (d.sent.length > 0) return
              const place = back ? outdentDraft(d.place, at) : indentDraft(d.place)
              insertTail.current = Promise.resolve(place)
              setDraft({ ...d, place })
            }}
            onShift={() => {}}
            onStep={() => {}}
            onBackspaceEmpty={() => {
              const before = d.place.after ?? d.place.parent
              closeDraft()
              if (before && d.sent.length === 0) setEditing({ id: before })
            }}
          />
        </div>
      </div>
    </li>
  )

  const row = (block: Block): ReactNode => {
    const kids = block.children ?? []
    const isCollapsed = collapsed.has(block.id)
    const pending = typed.get(block.id)
    const text = pending ?? block.text
    const level = headingLevel(text)
    const task = pending === undefined ? block.task : undefined
    const childDraft = draft?.place.parent === block.id ? draft : null
    return [
      <li className="block" key={block.id} data-block={block.id}>
        <div className={`block-row edit-highlight${editing?.id === block.id ? ' editing' : ''}${task && kids.length === 0 ? ' has-task' : ''}`}>
          <button
            type="button"
            className={`bullet${kids.length ? ' has-children' : ''}${isCollapsed ? ' collapsed' : ''}`}
            aria-label={isCollapsed ? 'Expand' : 'Collapse'}
            disabled={kids.length === 0}
            onClick={() =>
              setCollapsed((c) => {
                const next = new Set(c)
                if (!next.delete(block.id)) next.add(block.id)
                return next
              })
            }
          />
          {editing?.id === block.id ? (
            <div className="text">{blockEditor(block)}</div>
          ) : (
            // biome-ignore lint/a11y/noStaticElementInteractions: the block text is the click target; keyboard users reach blocks with the arrow keys once editing
            // biome-ignore lint/a11y/useKeyWithClickEvents: as above
            <div
              className={`text${level ? ` h${level}` : ''}${task === 'DONE' ? ' done' : ''}`}
              onClick={(e) => {
                if ((e.target as HTMLElement).closest('a, input, button') || window.getSelection()?.toString()) return
                closeDraft()
                setEditing({ id: block.id })
              }}
            >
              {task && (
                <input
                  type="checkbox"
                  className="task"
                  checked={task === 'DONE'}
                  aria-label={task === 'DONE' ? 'Mark not done' : 'Mark done'}
                  onChange={() => save(block, toggleTask(block.text))}
                />
              )}
              <BlockText block={block} pending={pending} />
            </div>
          )}
        </div>
        {(!isCollapsed && kids.length > 0) || childDraft ? (
          <ul className="children">
            {!isCollapsed && kids.map(row)}
            {childDraft && draftRow(childDraft)}
          </ul>
        ) : null}
      </li>,
      draft?.place.after === block.id ? draftRow(draft) : null,
    ]
  }

  const endDraft = draft && draft.place.page !== undefined ? draft : null
  return (
    <ul className="outline">
      {blocks.map(row)}
      {endDraft && draftRow(endDraft)}
      {!draft && (
        <li className="block add">
          <button type="button" className="add-block" onClick={() => openDraft({ page: target })}>
            {blocks.length === 0 ? (emptyHint ?? 'Write something…') : '+'}
          </button>
        </li>
      )}
    </ul>
  )
}
