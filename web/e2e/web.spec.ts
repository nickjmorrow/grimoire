import { expect, type Page, test } from '@playwright/test'

const ENROLL = 'http://localhost:18798'

// Chromium's built-in fake authenticator: a passkey device that says yes to every prompt.
async function addAuthenticator(page: Page) {
  const cdp = await page.context().newCDPSession(page)
  await cdp.send('WebAuthn.enable')
  await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: {
      protocol: 'ctap2',
      transport: 'internal',
      hasResidentKey: true,
      hasUserVerification: true,
      isUserVerified: true,
      automaticPresenceSimulation: true,
    },
  })
}

const blocks = (page: Page) => page.locator('.content .outline:not(.read-only) > .block[data-block] > .block-row .text')
const allBlocks = (page: Page) => page.locator('.content .outline:not(.read-only) .block[data-block] > .block-row .text')
const saved = (page: Page) => expect(page.locator('.save-badge')).toHaveCount(0)

test.describe.configure({ mode: 'serial' })
let page: Page

test.beforeAll(async ({ browser }) => {
  page = await browser.newPage()
  await addAuthenticator(page)
})
test.afterAll(() => page.close())

test('signed out: no notes, and no way to add a passkey from the public side', async () => {
  await page.goto('/page/Garden')
  await expect(page.getByRole('button', { name: 'Sign in with a passkey' })).toBeVisible()
  await expect(page.getByText('Compost')).toHaveCount(0)
  expect((await page.request.get('/api/page?title=Garden')).status()).toBe(401)
  expect((await page.request.post('/enroll/options', { headers: { Origin: 'http://localhost:18797' } })).status()).toBe(404)
  await page.getByRole('button', { name: 'Sign in with a passkey' }).click()
  await expect(page.locator('.status.error')).toBeVisible()
})

test('a passkey added on the private page signs in on the public one', async () => {
  await page.goto(ENROLL)
  await page.getByLabel('Name for this passkey').fill('test device')
  await page.getByRole('button', { name: 'Add a passkey' }).click()
  await expect(page.getByText('test device')).toBeVisible()

  await page.goto('/')
  await page.getByRole('button', { name: 'Sign in with a passkey' }).click()
  await expect(page.getByRole('main').getByRole('link', { name: 'Monday, January 5, 2026' })).toBeVisible()
  await expect(page.getByText('Rain all day')).toBeVisible()
})

test('reading: palette, links, tags, properties, tasks and linked references', async () => {
  await page.keyboard.press('ControlOrMeta+k')
  await page.getByLabel('Page name').fill('gard')
  await expect(page.locator('.palette li').first()).toHaveText('Garden')
  await page.keyboard.press('Enter')
  await expect(page.getByRole('heading', { name: 'Garden', level: 1 })).toBeVisible()
  await expect(allBlocks(page)).toHaveText(['Beds', 'water the [[Tomatoes]] #chores', 'Compost', 'Toolskind:: shed'])
  await expect(page.locator('.task')).not.toBeChecked()
  await expect(page.locator('.prop-key')).toHaveText('kind::')
  await expect(page.locator('.references')).toContainText('Sunday, January 4, 2026')

  await page.getByRole('link', { name: 'Tomatoes', exact: true }).first().click()
  await expect(page.getByRole('heading', { name: 'Tomatoes', level: 1 })).toBeVisible()
  await expect(page.locator('.text strong')).toHaveText('May')
  await expect(page.locator('.text code')).toHaveText('seed')
  await page.goBack()
  await page.getByRole('link', { name: '#chores' }).click()
  await expect(page.locator('.references')).toContainText('Read about')
})

test('editing: type, Enter for more lines, indent, move, check off, delete', async () => {
  await page.goto('/page/Scratch')
  await page.getByRole('button', { name: 'Nothing here yet. Click to write.' }).click()
  await page.keyboard.type('one')
  await page.keyboard.press('Enter')
  await page.keyboard.type('two')
  await page.keyboard.press('Enter')
  await page.keyboard.type('TODO three [[Garden]]')
  await page.keyboard.press('Enter')
  await page.keyboard.press('Enter') // an empty line ends the run
  await saved(page)
  await expect(blocks(page)).toHaveText(['one', 'two', 'three [[Garden]]'])

  // Edit in place.
  await blocks(page).nth(0).click()
  await page.keyboard.type(' more')
  await page.keyboard.press('Escape')
  await expect(blocks(page).nth(0)).toHaveText('one') // Escape cancels
  await blocks(page).nth(0).click()
  await page.keyboard.type(' more')
  await page.locator('.page-title').click() // clicking away saves
  await saved(page)
  await expect(blocks(page).nth(0)).toHaveText('one more')

  // Tab indents under the block above; Shift-Tab brings it back.
  await blocks(page).nth(1).click()
  await page.keyboard.press('Tab')
  await saved(page)
  await expect(blocks(page)).toHaveText(['one more', 'three [[Garden]]'])
  await expect(page.locator('.children .text')).toHaveText('two')
  await page.keyboard.press('Shift+Tab')
  await saved(page)
  await expect(blocks(page)).toHaveText(['one more', 'two', 'three [[Garden]]'])

  // Option-Up moves a block above its neighbour.
  await page.keyboard.press('Alt+ArrowUp')
  await saved(page)
  await expect(blocks(page)).toHaveText(['two', 'one more', 'three [[Garden]]'])
  await page.keyboard.press('Escape')

  // The checkbox marks the task done.
  await page.locator('.task').check()
  await saved(page)
  await expect(page.locator('.task')).toBeChecked()

  // Emptying a block and pressing Backspace deletes it.
  await blocks(page).nth(1).click()
  await page.keyboard.press('ControlOrMeta+a')
  await page.keyboard.press('Backspace')
  await page.keyboard.press('Backspace')
  await saved(page)
  await page.keyboard.press('Escape')
  await expect(blocks(page)).toHaveText(['two', 'three [[Garden]]'])

  // All of it is on the server, not just on screen.
  await page.reload()
  await expect(blocks(page)).toHaveText(['two', 'three [[Garden]]'])
  await expect(page.locator('.task')).toBeChecked()
})

test('writing in today’s empty journal creates the day', async () => {
  await page.goto('/')
  await page.getByRole('button', { name: 'Write something…' }).click()
  await page.keyboard.type('first line of the day')
  await page.keyboard.press('Enter')
  await page.keyboard.press('Escape')
  await saved(page)
  await page.reload()
  await expect(page.locator('.day').first()).toContainText('first line of the day')
})

test('search finds blocks; signing out removes the notes', async () => {
  await page.getByLabel('Search').fill('compost')
  await page.keyboard.press('Enter')
  await expect(page.locator('.hits')).toContainText('Garden')
  await page.getByRole('button', { name: 'Sign out' }).click()
  await expect(page.getByRole('button', { name: 'Sign in with a passkey' })).toBeVisible()
  await expect(page.locator('.hits')).toHaveCount(0)
  expect((await page.request.get('/api/titles')).status()).toBe(401)
})
