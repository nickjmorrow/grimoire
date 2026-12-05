# Grimoire web view — design

Date: 2026-12-05 · Status: approved in conversation

## Intent

The owner wants to read and edit his notes from a computer where the apps can't be installed and that can't join his private network (a managed work laptop). A browser is the only thing available there.

This reverses a non-goal of the main design ("a web app"). The web view is deliberately smaller than the apps: it is a second screen onto the hub's copy of the graph, not a third client with its own copy.

## Goals

- Read journals and pages, follow links and tags, see linked references, search, jump to a page by name.
- Edit blocks as an outliner: edit text, add, indent, outdent, move, delete.
- Every edit goes through Core (via `grim`), is recorded as the owner's (`--author me`), and reaches the apps by ordinary sync.
- Reachable from the public internet, behind a passkey.
- Looks like the Mac app (Midnight Sun tokens).

## Non-goals (v1)

Flashcard review, Mermaid diagrams, side-by-side panes, image upload, unlinked references, page rename/delete, offline use, a phone layout, multiple users.

## Anti-goals

- No copy of the notes outside the hub: nothing in browser storage, no service worker, `Cache-Control: no-store` on every data response.
- No second implementation of Grimoire's own syntax rules (`[[links]]`, `#tags`, `((refs))`, `key:: value`, task markers). Core parses; the browser draws.
- No way to register a login from the public internet.

## Approaches

1. **Node server that runs `grim` per request (chosen).** Same shape as the MCP server and the other self-hosted apps on the hub host. No new sync logic, no new Swift server dependency; a process spawn per request is fine for one user.
2. **Swift HTTP server linked to Core.** Faster per request and typed end to end, but adds a server framework and a second long-running process holding the graph, for no user-visible gain.
3. **A real client in the browser (Core compiled to WebAssembly, own copy, own sync).** Works offline, but re-implements storage and sync and leaves a copy of the notes on the machine, which is the thing to avoid.

## Design

### Units

| Unit | Purpose |
|---|---|
| `Core` `BlockSyntax.spans` | Splits block text into drawable pieces. New, public, tested in Core. |
| `grim --spans` | Global flag: block JSON gains `spans`, `task`, `properties`. Off by default, so existing callers see no change. |
| `web/src/server` | Hono app on Node: auth, JSON API over `grim`, serves the built client and assets. |
| `web/src/client` | React single-page app: sidebar, journals, page, search, palette, outline editor. |
| `web/ops` | launchd plist, run script, deploy script (test → build → copy → restart → verify). |

### Spans

`BlockSyntax.spans(_ text: String) -> [Span]`, where a span is `text`, `pageLink(name)`, `tag(name)` or `blockRef(id)`, covering the whole text in order; each carries the source substring. Built on the existing `scan`, so code spans and fences are respected exactly as indexing respects them. JSON: `{"kind":"text|link|tag|ref","text":"…","name":"…"}`. `task` is `TODO|DOING|DONE` or absent; `properties` is `[{"key","value"}]`.

Standard inline Markdown inside `text` spans (bold, italic, code, links, headings, strike) is drawn in the browser by a small renderer; that is CommonMark, not Grimoire's own rules.

### API (all under `/api`, JSON, session required except `auth/*`)

| Route | Does |
|---|---|
| `GET /api/journals?before=YYYY-MM-DD&limit=7` | Journal pages, newest first, with blocks |
| `GET /api/page?title=` | Page, blocks, backlinks |
| `GET /api/search?q=` | Hits with page titles |
| `GET /api/sidebar` | Favorites, recents |
| `GET /api/titles` | Every page title (palette, link targets) |
| `GET /api/asset/*` | A file from the graph's `assets/` |
| `POST /api/blocks` `{page? , parent?, after?, text}` | Insert one block |
| `PATCH /api/blocks/:id` `{text}` | Edit text |
| `POST /api/blocks/:id/move` `{parent? , after?, page?}` | Move |
| `DELETE /api/blocks/:id` | Delete with children |
| `POST /api/favorite` `{title, on}` | Favorite |
| `POST /api/auth/login/options`, `/verify`, `POST /api/auth/logout`, `GET /api/auth/session` | Passkey login |

Writes go through one queue in the client; when it empties, everything on screen is refetched, so the page is redrawn from the truth.

### Login and exposure

- **Two listeners in one process.** The *app* listener is the one published to the internet. The *enroll* listener is published only on the private network and is the only place a passkey can be registered or removed. Both sit on 127.0.0.1 behind the host's proxy.
- **Passkeys (WebAuthn)** with `@simplewebauthn/server` and `/browser`; user verification required; credentials in a JSON file (mode 600) in the app's data folder. Relying-party ID and allowed origins come from the environment.
- **Sessions** are random 32-byte ids held in server memory (a restart signs everyone out): 8 hours at most, 30 minutes idle. Cookie: `HttpOnly; Secure; SameSite=Strict; Path=/`.
- **Writes** also require an `Origin` that matches an allowed origin and an `X-Grimoire: 1` header.
- **Headers:** strict Content-Security-Policy (self only), `no-store`, `X-Content-Type-Options`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY`.
- **Login attempts** are limited to 10 a minute per process.
- The page served before login holds no notes.

### Client

- **Layout:** sidebar (Journals, favorites, recents, search box) and one content column. ⌘K opens a page-jump palette over titles; choosing a title that doesn't exist opens an empty page (created on first block).
- **Journals:** today on top (shown even when empty), older days below, more on scroll.
- **Page:** title, outline, then linked references grouped by source page.
- **Outline editor:** click a block to edit its raw text in place. Enter saves and opens a new block below; an empty new block is never saved. Tab / Shift-Tab indent and outdent; ⌥↑ / ⌥↓ move among siblings; Backspace in an empty block deletes it; Escape cancels. Task markers draw as checkboxes that toggle `TODO`/`DONE`. Blocks with children collapse (in memory only).
- **Theme:** CSS variables generated from `midnight-sun.json` and `midnight-sun-light.json`; follows the system light/dark setting.

### Constraints

- This repo is public: no hostnames, addresses or personal text in code, tests, fixtures or docs. Machine values live in the gitignored `web/.env` and `CLAUDE.local.md`.
- Node 26+ (runs TypeScript directly), pnpm, Hono, React 19, Vite, Vitest, Playwright, Biome — the same stack as the owner's other web apps.
- Tests never touch a real graph: server tests and Playwright seed a throwaway graph through `grim`.

### Left to the builder

File layout inside `web/src`, the inline Markdown renderer's internals, exact CSS.

### Deploy note

The hub host runs an older `grim`/`grim-sync` than this repo and its database is one migration behind (v5; v6 adds indexes only). Deploying the web view upgrades both binaries. The upgrade is rehearsed on a copy of the hub database first, and the hub database is backed up before the real run.
