// Draws a block's text. Grimoire's own syntax (links, tags, block refs, task markers) arrives already parsed
// from Core as spans; this file only draws them, plus ordinary inline Markdown inside the plain-text spans.

import { Fragment, type ReactNode } from 'react'
import type { Block, Span } from '../shared/types.ts'
import { navigate, pagePath } from './router.ts'

const INLINE =
  /```[^\n]*\n?([\s\S]*?)(?:```|$)|`([^`\n]+)`|!\[([^\]\n]*)\]\(([^)\s]+)\)|\[([^\]\n]+)\]\(([^)\s]+)\)|\*\*([^\n]+?)\*\*|~~([^\n]+?)~~|(?<![\w*])\*([^*\n]+?)\*(?![\w*])|(?<![\w_])_([^_\n]+?)_(?![\w_])|(https?:\/\/[^\s<>)\]]+)/g
const PROPERTY_KEY = /^([A-Za-z0-9_.-]+)::(?=\s|$)/
const HEADING = /^(#{1,3}) /
const ASSET = /^assets\/([a-f0-9]{64}(?:\.[a-z0-9]{1,5})?)$/
const SAFE_URL = /^(https?:|mailto:)/i

type Line = { start: boolean }

function plain(text: string, line: Line, key: string): ReactNode[] {
  const out: ReactNode[] = []
  text.split('\n').forEach((part, i) => {
    if (i > 0) {
      out.push(<br key={`${key}b${i}`} />)
      line.start = true
    }
    let rest = part
    const prop = line.start ? PROPERTY_KEY.exec(part) : null
    if (prop) {
      out.push(
        <span className="prop-key" key={`${key}k${i}`}>
          {prop[1]}::
        </span>,
      )
      rest = part.slice(prop[0].length)
    }
    if (rest !== '') {
      out.push(<Fragment key={`${key}t${i}`}>{rest}</Fragment>)
      line.start = false
    }
  })
  return out
}

function link(url: string, label: ReactNode, key: string): ReactNode {
  if (!SAFE_URL.test(url)) return <Fragment key={key}>{label}</Fragment>
  return (
    <a key={key} href={url} target="_blank" rel="noopener noreferrer" className="ext">
      {label}
    </a>
  )
}

/** Ordinary inline Markdown: code, bold, italic, strike, links, images from the graph's assets, bare URLs. */
export function markdown(text: string, line: Line = { start: true }, key = 'm'): ReactNode[] {
  const out: ReactNode[] = []
  let at = 0
  let n = 0
  for (const m of text.matchAll(INLINE)) {
    const k = `${key}.${n++}`
    if (m.index > at) out.push(...plain(text.slice(at, m.index), line, `${k}p`))
    at = m.index + m[0].length
    line.start = false
    if (m[0].startsWith('```')) out.push(<pre key={k}>{m[1]}</pre>)
    else if (m[2] !== undefined) out.push(<code key={k}>{m[2]}</code>)
    else if (m[4] !== undefined && m[0].startsWith('!')) {
      const asset = ASSET.exec(m[4])
      // A voice note's recording plays in the apps; here its transcript (the block's other lines) stands for it.
      if (asset && /\.(m4a|mp3|wav|aac)$/.test(asset[1]!))
        out.push(
          <span key={k} className="voice-recording">
            recording
          </span>,
        )
      else out.push(asset ? <img key={k} src={`/api/asset/${asset[1]}`} alt={m[3] ?? ''} loading="lazy" /> : link(m[4], m[3] || m[4], k))
    } else if (m[6] !== undefined) out.push(link(m[6], markdown(m[5]!, line, k), k))
    else if (m[7] !== undefined) out.push(<strong key={k}>{markdown(m[7], line, k)}</strong>)
    else if (m[8] !== undefined) out.push(<s key={k}>{markdown(m[8], line, k)}</s>)
    else if (m[9] !== undefined || m[10] !== undefined) out.push(<em key={k}>{markdown((m[9] ?? m[10])!, line, k)}</em>)
    else if (m[11] !== undefined) out.push(link(m[11], m[11], k))
  }
  if (at < text.length) out.push(...plain(text.slice(at), line, `${key}.end`))
  return out
}

function PageLink({ title, className, children }: { title: string; className: string; children: ReactNode }) {
  return (
    <a
      href={pagePath(title)}
      className={className}
      onClick={(e) => {
        if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return
        e.preventDefault()
        e.stopPropagation()
        navigate(pagePath(title))
      }}
    >
      {children}
    </a>
  )
}

function drawSpan(span: Span, line: Line, key: string): ReactNode {
  if (span.kind === 'text') return <Fragment key={key}>{markdown(span.text, line, key)}</Fragment>
  line.start = false
  if (span.kind === 'link')
    return (
      <Fragment key={key}>
        <span className="bracket">[[</span>
        <PageLink title={span.name!} className="page-link">
          {span.name}
        </PageLink>
        <span className="bracket">]]</span>
      </Fragment>
    )
  if (span.kind === 'tag')
    return (
      <PageLink key={key} title={span.name!} className="tag chip">
        #{span.name}
      </PageLink>
    )
  return (
    <span key={key} className="block-ref" title={span.name}>
      block reference
    </span>
  )
}

/** The heading level a block's text starts with (`# `, `## `, `### `), or 0. */
export const headingLevel = (text: string) => HEADING.exec(text)?.[1]!.length ?? 0

/**
 * A block's text as drawn. `pending` is text typed here that the server hasn't confirmed yet:
 * it is shown plain until the parsed version comes back.
 */
export function BlockText({ block, pending }: { block: Block; pending?: string }) {
  let spans: Span[] = pending === undefined ? block.spans : [{ kind: 'text', text: pending }]
  const text = pending ?? block.text
  // The task marker is drawn as a checkbox and the heading marks as size, so neither is shown as text.
  const hidden = (block.task && pending === undefined ? block.task.length + 1 : 0) || (HEADING.exec(text)?.[0].length ?? 0)
  if (hidden > 0 && spans[0]?.kind === 'text') spans = [{ kind: 'text', text: spans[0].text.slice(hidden) }, ...spans.slice(1)]
  const line: Line = { start: hidden === 0 }
  return <>{spans.map((s, i) => drawSpan(s, line, `s${i}`))}</>
}

/** A search snippet: the server marks matches with [brackets]. */
export function Snippet({ text }: { text: string }) {
  return (
    <>
      {text
        .split(/(\[[^\]]*\])/)
        .map((part, i) =>
          part.startsWith('[') && part.endsWith(']') ? <mark key={`${i}${part}`}>{part.slice(1, -1)}</mark> : <Fragment key={`${i}${part}`}>{part}</Fragment>,
        )}
    </>
  )
}
