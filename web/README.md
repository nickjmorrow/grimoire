# Grimoire web view

A browser view of a Grimoire graph, for a computer where the apps can't be installed: journals, pages, links, linked references, search, and outline editing, behind a passkey. Design: [docs/superpowers/specs/2026-12-05-web-view-design.md](../docs/superpowers/specs/2026-12-05-web-view-design.md).

It is a second screen onto the hub's copy of the graph, not another client: the server runs the `grim` CLI for every read and write, edits are recorded as the owner's and reach the apps by ordinary sync, and the browser keeps nothing.

```
 browser (React) ──/api──▶ Node server (Hono) ──▶ grim --json --spans ──▶ the hub's graph
        ▲                        │
        └── passkey sign-in ─────┘   second listener, private network only: add or remove passkeys
```

- **Core does the parsing.** `grim --spans` returns each block already split into text, page links, tags and block references, with its task marker and properties. The browser only draws them (plus ordinary inline Markdown).
- **Two listeners.** `PORT` is the app, meant to be published. `ENROLL_PORT` is the passkey page, meant to stay on a private network: it is the only place a passkey can be registered or removed.
- **Sessions** live in server memory: 8 hours at most, 30 minutes idle. A restart signs everyone out.

## Running it

Requirements: Node 26+, pnpm, and a `grim` built from this checkout.

```sh
swift build -c release --product grim --package-path ../CLI
pnpm install
cp .env.example .env    # then fill it in
pnpm build && pnpm start
```

`scripts/check` runs format, lint, types, the server tests and the Playwright checks (which sign in with Chromium's built-in fake passkey device), all against a throwaway graph. `ops/deploy.sh` checks, builds, copies the app and `grim` to the server in `.env`, and restarts the launchd service.

## Editing keys

Click a block to edit it. Enter saves and starts a new block below (Shift-Enter for a line break); an empty new block is dropped. Tab and Shift-Tab indent and outdent. Option-Up and Option-Down move a block among its siblings. Up and Down at the edge of a block step to its neighbour. Backspace in an emptied block deletes it. Escape cancels. ⌘K (or Ctrl-K) jumps to a page by name.
