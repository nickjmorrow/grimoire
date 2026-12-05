// Copies SharedUI's web tokens into the web view, as lint/sync does for the apps' lint rules.
// Usage (from web/): node scripts/sync-shared-ui.ts <shared-ui checkout at the version UI/Package.resolved pins>
// Writes src/client/shared-ui/tokens.css (spacing, radii, motion, overlays, text roles and components, unchanged),
// src/client/shared-ui/grimoire.css (the Grimoire theme's faces and colors: dark by default, light when the system is light),
// src/client/shared-ui/fonts/ (the theme's font files and their licence)
// and src/client/shared-ui/VERSION. scripts/check fails when VERSION differs from the apps' SharedUI version.

import { execFileSync } from 'node:child_process'
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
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
// The theme's faces are the second :root block (the first is the shared tokens, which tokens.css already has), after the
// theme's @font-face rules. Font files are served from this app (the page's CSP is self-only), so each rule keeps only
// its woff2 source, which sits beside this CSS in fonts/.
const facesAt = html.indexOf(':root {', html.indexOf('/* Components'))
const faces = html.slice(facesAt + 7, html.indexOf('\n}', facesAt)).trim()
const fontFaces = (html.slice(html.indexOf('/* Components'), facesAt).match(/^@font-face \{.*\}$/gm) ?? []).map((rule) =>
  rule.replace(/src: [^;]*;/, (src) => `src: ${src.match(/url\('fonts\/[^']+\.woff2'\) format\('woff2'\)/)?.[0].replace("url('", "url('./") ?? ''};`),
)
const indent = (s: string, pad: string) =>
  s
    .split('\n')
    .map((l) => pad + l.trim())
    .join('\n')

const header = `/* SharedUI ${version}, Grimoire theme. Copied by scripts/sync-shared-ui.ts from docs/reference/grimoire.html; do not edit. */`
const theme = `${header}
${fontFaces.map((rule) => `${rule}\n`).join('')}:root {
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
rmSync(join(dest, 'fonts'), { recursive: true, force: true })
if (existsSync(join(reference, 'fonts'))) cpSync(join(reference, 'fonts'), join(dest, 'fonts'), { recursive: true })
writeFileSync(join(dest, 'VERSION'), `shared-ui: ${version}\n`)
console.log(`Synced SharedUI ${version} web tokens into ${dest}`)
