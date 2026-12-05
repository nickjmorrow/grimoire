// Colors, spacing and components come from SharedUI (shared-ui/tokens.css and shared-ui/grimoire.css, which follow the
// system light or dark setting). The outline's reader sizes come from the apps' theme file, so the page reads like the apps.

import theme from '../../../UI/Sources/GrimoireUI/Resources/midnight-sun.json' with { type: 'json' }

export function startTheme(): void {
  const style = document.documentElement.style
  style.setProperty('--body-size', `${theme.fonts.bodySize}px`)
  style.setProperty('--title-size', `${theme.fonts.titleSize}px`)
  style.setProperty('--code-size', `${theme.fonts.codeSize}px`)
  style.setProperty('--line-height', String(theme.fonts.lineHeightMultiple))
  style.setProperty('--indent', `${theme.spacing.indent}px`)
  style.setProperty('--block-gap', `${theme.spacing.blockGap}px`)
  style.setProperty('--page-padding', `${theme.spacing.pagePadding}px`)
}
