---
name: trello-card
description: Create a Trello card on the {{trello_board}} board to jot down a need (a feature, bug, or analysis idea) — NOT an analysis. Captures the intent plus the user's general observations, never a code investigation. Asks the user clarifying questions instead of navigating the codebase. Use when the user says "create a Trello card", "make a card for X", or invokes "/{{prefix}}trello-card".
argument-hint: "[the need to capture, e.g. 'add a button that opens the tool-selection panel']"
groups: ["trello"]
---

# Create a Trello Card (capture a need)

Create a Trello card that **captures a need** — something to do — plus any **general observations** the user makes. This is NOT an analysis: do **not** navigate the codebase, do **not** produce a Problem / Findings / Plan breakdown, do **not** write a bulleted analysis. The card records *what the user wants to do* and *their notes*, nothing more.

To enrich or clarify, **ask the user questions** — never go digging in the code.

## Golden rules

- **No code navigation.** Don't read source files, don't grep, don't trace. If you need more, ask the user.
- **Capture, don't analyze.** Short statement of the need + the user's observations. No analysis sections.
- **Card content is English** (the board is English). The conversation stays in the user's language; translate the need/observations into English for the card.
- **Outward action** — always show the proposed card and get explicit confirmation before creating it.
- **Never rely on the MCP's default board.** The Trello MCP persists an active board in `~/.trello-mcp/config.json`, which is global to the machine and shared by every project. Resolve `{{trello_board}}` to an id yourself (Step 0) and pass that `boardId` on every call. Never call `mcp__trello__set_active_board` — it would silently redirect other projects.

## Title format

```
{{trello_prefix}}-<idShort> | <Type> | C<n>·<Size> | <concise title>
```

- **`{{trello_prefix}}-`** — the ticket-id prefix followed by a literal hyphen. The configured prefix carries **no trailing separator**; the hyphen belongs to the title format. Emit exactly one hyphen between the prefix and the number.
- **`<idShort>`** — the Trello card number. It is assigned by Trello **only after creation**, so the card is created first with a provisional title, then renamed with the real number (see Step 6).
- **`<Type>`** — exactly one of:
  - `Bug` — something is broken / wrong behavior
  - `Feat` — new capability or a change to existing behavior
  - `Analysis` — investigation / spike / decision still open
- **`C<n>·<Size>`** — effort code (you decide it, conveying roughly how big it is):
  - `C<n>` = conceptual complexity, 1–5: `C1` trivial (text/config) · `C2` small, localized · `C3` medium, a few files / one area · `C4` large, multi-area or cross-cutting · `C5` very large / architectural / high uncertainty
  - `<Size>` = work volume T-shirt: `S` (< half a day) · `M` (~1–2 days) · `L` (multi-day)
- **`<concise title>`** — a short imperative phrase, English, no trailing period.

Example: `{{trello_prefix}}-101 | Feat | C3·M | Add tool-selection panel button to the chat composer`

## Description format

Plain prose, English, light. No analysis structure. Pattern:

```
<one short paragraph: what the user wants to do — the need, in their words, in English>

## Notes
<the general observations the user gave — short prose or a few lines; NOT an analysis breakdown>
```

- Omit the `## Notes` section entirely if the user gave no observations.
- Never invent observations, plans, file references, or effort breakdowns. Only what the user actually said.

---

## Step 0 — Bind the board

Do this first, before anything else. It resolves the board **name** from config into the **id** every later call must carry.

1. `mcp__trello__list_boards`.
2. Find the board whose `name` matches `{{trello_board}}` (case-insensitive, exact — not a prefix or substring match). Capture its `id` as `boardId`.
3. **Not found** → stop. Show the available board names and tell the user that `trello.board` in `ai-feature-builder.config.json` doesn't match any board they can access. Don't guess a near-match, don't fall back to the default board.
4. **More than one match** → stop and ask which one.

Carry `boardId` into every subsequent MCP call that accepts it. Do **not** call `mcp__trello__set_active_board`.

## Step 1 — Read the request

`$ARGUMENTS` is the need to capture (e.g. *"add a button that opens the tool-selection panel"*). If it's empty, ask the user: *"What's the card about?"* and stop until answered.

## Step 2 — Enrich by asking (never by reading code)

Ask only what you genuinely need to fill the card. Keep it to a few short questions, batched. Typical gaps:

- **Type** — if not obvious from the request, ask: Bug, Feat, or Analysis?
- **Observations** — ask: *"Any observations or constraints you want noted on the card?"*
- **Priority** — ask only if it seems relevant: is this important / urgent?
- **Target list** — default is `To Do`; ask only if the user hinted at a different list.

Do **not** ask code-discovery questions you'd answer by reading files — that's not this skill's job.

## Step 3 — Decide Type and effort code

From the request and answers, pick the `Type` and propose `C<n>·<Size>` using the scale above. State your reasoning in one line so the user can adjust.

## Step 4 — Compose and confirm

Show the user the proposed card:

- **Title** (use `{{trello_prefix}}-?` as a placeholder for the number, which Trello assigns on creation)
- **Description** (English, light, as per the format)
- **Labels** that will be applied (see Step 5)
- **Target list** (default `To Do`)

Ask: *"Create this card?"* Do not proceed until the user confirms.

## Step 5 — Resolve list and labels

Resolve IDs dynamically (don't hardcode — they can change), always against the `boardId` from Step 0.

1. `mcp__trello__get_lists` with `boardId` → find the target list by name (default `To Do`).
2. `mcp__trello__get_board_labels` with `boardId` → look up the labels you need.

> `get_board_labels` and `create_label` are not documented as accepting `boardId`. Pass it anyway, then **sanity-check the result**: if the returned labels clearly belong to a different board (unknown names, or an empty set on a board you know has labels), stop and report it rather than creating labels on the wrong board.

**Type label** (always apply one; create it if missing with `mcp__trello__create_label`):

| Type | Label name | Color |
| --- | --- | --- |
| Bug | `BUG` | `red` |
| Feat | `FEAT` | `green` |
| Analysis | `ANALYSIS` | `purple` |

**Priority label** (apply only if the user flagged it; create if missing):

| Priority | Label name | Color |
| --- | --- | --- |
| Important / urgent | `important` | `black` |
| Caution / watch out | `warning` | `orange` |

Collect the resolved label IDs into an array.

## Step 6 — Create, then number the card

1. Create the card with a **provisional** title (the final title minus the number — Trello hasn't assigned it yet):
   - `mcp__trello__add_card_to_list` with `boardId`, `listId`, `name` = `<Type> | C<n>·<Size> | <concise title>`, `description`, `labels`.
2. Read the real number: from the create response (or `mcp__trello__get_card` with `cardId`) take `idShort`.
3. Rename to the final title with `mcp__trello__update_card_details`:
   - `boardId`, `cardId`, `name` = `{{trello_prefix}}-<idShort> | <Type> | C<n>·<Size> | <concise title>`.

> The MCP does not expose card position, so new cards land where Trello defaults (bottom of `To Do`). If the user explicitly needs it at the top, tell them it has to be dragged up manually.

## Step 7 — Report

Report the result in one line: the final title and the card's `shortUrl`.
