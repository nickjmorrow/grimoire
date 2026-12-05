import type { Block } from '../shared/types.ts'
import { indent, indentDraft, locate, moveDown, moveUp, outdent, outdentDraft, toggleTask, visibleOrder } from './outlineOps.ts'

const b = (id: string, children: Block[] = []): Block => ({ id, pageId: 'p', parentId: null, text: id, author: 'me', spans: [], properties: [], children })
// a
//   a1
//   a2
// c
const tree = [b('a', [b('a1'), b('a2')]), b('c')]
const at = locate(tree)

describe('outline moves', () => {
  it('indents under the block above, and not at all when first', () => {
    expect(indent(at.get('a2')!)).toEqual({ id: 'a2', place: { parent: 'a1' } })
    expect(indent(at.get('c')!)).toEqual({ id: 'c', place: { parent: 'a' } })
    expect(indent(at.get('a1')!)).toBeNull()
    expect(indent(at.get('a')!)).toBeNull()
  })

  it('outdents to just after the parent, and not at all at the top level', () => {
    expect(outdent(at.get('a1')!)).toEqual({ id: 'a1', place: { after: 'a' } })
    expect(outdent(at.get('c')!)).toBeNull()
  })

  it('moves up by sending the block above after this one', () => {
    expect(moveUp(at.get('a2')!)).toEqual({ id: 'a1', place: { after: 'a2' } })
    expect(moveUp(at.get('a1')!)).toBeNull()
    expect(moveDown(at.get('a')!)).toEqual({ id: 'a', place: { after: 'c' } })
    expect(moveDown(at.get('c')!)).toBeNull()
  })

  it('moves an unsaved block the same way', () => {
    expect(indentDraft({ after: 'a1' })).toEqual({ parent: 'a1' })
    expect(indentDraft({ page: 'Garden' })).toEqual({ page: 'Garden' })
    expect(outdentDraft({ parent: 'a' }, at)).toEqual({ after: 'a' })
    expect(outdentDraft({ after: 'a2' }, at)).toEqual({ after: 'a' })
    expect(outdentDraft({ after: 'c' }, at)).toEqual({ after: 'c' })
  })

  it('lists what is on screen, top to bottom', () => {
    expect(visibleOrder(tree, new Set())).toEqual(['a', 'a1', 'a2', 'c'])
    expect(visibleOrder(tree, new Set(['a']))).toEqual(['a', 'c'])
  })
})

describe('task checkbox', () => {
  it('cycles the marker and leaves other text alone', () => {
    expect(toggleTask('TODO water')).toBe('DONE water')
    expect(toggleTask('DOING water')).toBe('DONE water')
    expect(toggleTask('DONE water')).toBe('TODO water')
    expect(toggleTask('TODOS are fun')).toBe('TODOS are fun')
  })
})
