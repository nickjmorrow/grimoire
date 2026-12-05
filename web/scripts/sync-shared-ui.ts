// Copies SharedUI's web tokens into the web view, as lint/sync does for the apps' lint rules.
// Usage (from web/): node scripts/sync-shared-ui.ts <shared-ui checkout at the version UI/Package.resolved pins>
// Writes src/client/shared-ui/tokens.css (spacing, radii, motion, overlays, text roles and components, unchanged),
// src/client/shared-ui/grimoire.css (the Grimoire theme's colors: dark by default, light when the system is light)
// and src/client/shared-ui/VERSION. scripts/check fails when VERSION differs from the apps' SharedUI version.

import { execFileSync } from 'node:child_process'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const checkout = process.argv[2]
if (!checkout) {
  console.error('Usage: node scripts/sync-shared-ui.ts <shared-ui checkout>')
  process.exit(2)
}
const reference = join(checkout, 'docs/reference')
const version = execFileSync('git', ['-C', checkout, 'describe', '--tags', '--always', '--dirty'], { encoding: 'utf8' }).trim()
const dest = join(import.meta.dirname, '../src/client/shared-ui')

const html = readFileSync(join(reference, 'grimoire.html'), 'utf8')
const block = (selector: string): string => {
  const start = html.indexOf(`\n${selector} {`)
  if (start < 0) throw new Error(`no "${selector}" block in grimoire.html`)
  const end = html.indexOf('\n}', start)
  return html.slice(start + selector.length + 3, end).trim()
}
// The theme's faces are the second :root block (the first is the shared tokens, which tokens.css already has).
const faces = html.slice(html.indexOf(':root {', html.indexOf('/* Components')) + 7, html.indexOf('\n}', html.indexOf(':root {', html.indexOf('/* Components')))).trim()
const indent = (s: string, pad: string) =>
  s
    .split('\n')
    .map((l) => pad + l.trim())
    .join('\n')

const header = `/* SharedUI ${version}, Grimoire theme. Copied by scripts/sync-shared-ui.ts from docs/reference/grimoire.html; do not edit. */`
const theme = `${header}
:root {
${indent(faces, '  ')}
  color-scheme: dark;
${indent(block('.scheme-dark'), '  ')}
}
@media (prefers-color-scheme: light) {
  :root {
    color-scheme: light;
${indent(block('.scheme-light'), '    ')}
  }
}
`

mkdirSync(dest, { recursive: true })
writeFileSync(join(dest, 'tokens.css'), readFileSync(join(reference, 'tokens.css'), 'utf8'))
writeFileSync(join(dest, 'grimoire.css'), theme)
writeFileSync(join(dest, 'VERSION'), `shared-ui: ${version}\n`)
console.log(`Synced SharedUI ${version} web tokens into ${dest}`)
