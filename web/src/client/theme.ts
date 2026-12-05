// The apps' theme files drive the page: each token becomes a CSS variable, following the system light or dark setting.

import dark from '../../../UI/Sources/GrimoireUI/Resources/midnight-sun.json' with { type: 'json' }
import light from '../../../UI/Sources/GrimoireUI/Resources/midnight-sun-light.json' with { type: 'json' }

type Theme = typeof dark

const kebab = (s: string) => s.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`)

function apply(theme: Theme): void {
  const style = document.documentElement.style
  for (const [name, value] of Object.entries(theme.colors)) style.setProperty(`--${kebab(name)}`, value)
  style.setProperty('--body-size', `${theme.fonts.bodySize}px`)
  style.setProperty('--title-size', `${theme.fonts.titleSize}px`)
  style.setProperty('--code-size', `${theme.fonts.codeSize}px`)
  style.setProperty('--line-height', String(theme.fonts.lineHeightMultiple))
  style.setProperty('--indent', `${theme.spacing.indent}px`)
  style.setProperty('--block-gap', `${theme.spacing.blockGap}px`)
  style.setProperty('--page-padding', `${theme.spacing.pagePadding}px`)
  style.setProperty('--radius', `${theme.radius}px`)
  style.colorScheme = theme.appearance
}

export function startTheme(): void {
  const prefersLight = window.matchMedia('(prefers-color-scheme: light)')
  const pick = () => apply(prefersLight.matches ? (light as Theme) : dark)
  pick()
  prefersLight.addEventListener('change', pick)
}
