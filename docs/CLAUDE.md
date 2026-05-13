# Design Docs Style Guide

How to write and maintain design docs in this repo. Loads automatically when Claude works under `docs/`.

## Doc taxonomy

Four flavors, each with a fixed home:

| Flavor | Audience | Where it lives | When to write |
|---|---|---|---|
| **`<FEATURE>_DESIGN.md`** | Humans (designers, devs reading later) | `docs/<FEATURE>_DESIGN.md` | Narrative source-of-truth per system. Updated as decisions land. Exemplars: `FARMING_DESIGN.md`, `MINING_DESIGN.md`, `DROP_SYSTEM.md`, `SAVE_DESIGN.md` |
| **Technical spec** | The implementer | `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md` | One-shot implementation contract for a specific PR. Tables, code snippets, exact file lists, test plan. Exemplars: `2026-05-12-save-system-v1-design.md`, `2026-05-11-per-slot-sell-design.md` |
| **Narrative overview** | Humans reading the docs site | `docs/superpowers/specs/YYYY-MM-DD-<topic>-overview.md` | Optional human-readable companion to the technical spec. Exemplar: `2026-05-11-per-slot-sell-overview.md` |
| **Implementation plan** | The agent or dev executing | `docs/superpowers/plans/YYYY-MM-DD-<topic>.md` | Generated via `superpowers:writing-plans`. TDD-flavored task list, one task per checkbox. Spec → plan → execute. |

Both narrative paths exist because they serve different readers:
- `<FEATURE>_DESIGN.md` is the **lasting** doc, kept up to date as the feature evolves. Tracks the whole system over time.
- `<topic>-overview.md` is a **point-in-time** narrative for a specific PR, frozen at spec time. Doesn't have to be updated post-ship.

When in doubt for a new system: write `<FEATURE>_DESIGN.md` at `docs/` level. The overview pattern is reserved for features that get a heavy docs-site treatment.

## `<FEATURE>_DESIGN.md` shape

Section order (skip what doesn't apply, but keep this order when present):

1. **Title** — `# <Feature> Design Doc`, one line
2. **Intro paragraph** — 1-2 sentences: design source-of-truth, mirrors-which-other-doc, living document
3. **Status blockquote** — `> **Status (YYYY-MM-DD):** ✅ SHIPPED ...` or `⏳ Spec ready, implementation pending` or `❌ Deferred — reasoning`
4. **Scope note blockquote(s)** — what's IN, what's OUT (point to where the OUT bits live)
5. **In plain language** — narrative paragraph. What the player actually experiences. End with an `![ASCII alt text](images/...-hero.svg)` placeholder line even if the SVG doesn't exist yet — it documents the visual intent
6. **Section 1: Why this system / Why now** — design rationale. Reference `GDD.md` if the feature is part of a documented spine system; reference companion systems if any.
7. **Section 2: The closed-loop plan** — the committed picks. Always includes:
   - A **Design picks table** with columns `Question | Pick | Reasoning`
   - A **Stage / State / Module table** if the system has discrete state machine or component decomposition
8. **Numbered Steps** — `### Step N — Title ✅ SHIPPED` (or no flag if pending). Each step has:
   - **Why:** one paragraph design rationale
   - **Spec:** bulleted concrete behavior
   - **Implementation:** how it lands in code (file names, autoload structure, etc.)
9. **Comparison section** (optional) — table of how shipped games handle the same problem. Useful for context, especially for systems with strong genre precedent.
10. **Deferred items** — table with columns `Feature | Why deferred | When it lands`. Each entry must have a *reason*, not just a name.
11. **Design principles** — numbered list of constraints. The principles that drove THIS design specifically. Not abstract software-engineering principles.
12. **Open design questions** — numbered list. Questions deferred to playtesting or future passes.
13. **Changelog** — table of `Date | Change`. Append-only. Captures decisions, scope shifts, ships.

## Voice characteristics

Read `FARMING_DESIGN.md` if you've forgotten the voice. Concrete signals:

- **"You do X, the game does Y"** framing in "In plain language". Avoid passive voice and architecture-speak in the intro. Save the technical terms for Sections 2+.
- **Concrete numbers everywhere**: `60s decay`, `5×4 patch`, `4 directions`, `70% rock / 20% iron / 10% copper`. No "configurable thresholds" hand-waving.
- **Honest about trade-offs**: "atomic + bak catches structural corruption, NOT semantic." Don't oversell a mechanism.
- **Status flags inline**: `✅ SHIPPED`, `⏳ pending`, `**DEFERRED**`, `(impl deferred)`. The reader should see at a glance what's real.
- **Cross-references**: When a decision is scoped to another doc, link by file name (`see DROP_SYSTEM.md §3`). When you defer something, name the doc it'll land in (`belongs in ECONOMICS_DESIGN.md`).
- **"Pick" not "option"**: Decisions are committed. Tables read `Question | Pick | Reasoning`, not `Question | Options | TBD`.
- **No em dashes** anywhere — use ` — ` (hyphen-space-hyphen) if you really need that beat, but parenthesis or sentence-split is usually better.
- **No AI vocabulary**: avoid "delve, crucial, robust, comprehensive, nuanced, multifaceted, furthermore, moreover, pivotal, landscape, tapestry, underscore, foster, showcase, intricate, vibrant, fundamental, significant." If you catch yourself reaching for these, the sentence is probably flabby anyway.

## Technical spec shape

Different doc, different style. Specs at `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`:

1. **Status header** — date, who reviewed, what review pass
2. **Goal** — one paragraph
3. **Scope** — bulleted "In v1" / "Out of v1 (deliberate)" sections
4. **Architecture** — subsections per concern (format, file layout, schema, load flow, save flow, triggers, UI). Pseudocode in fenced blocks. Tables for module-by-module schemas.
5. **Versioning + Migration** — explicit, even if v1 has no real migrations yet
6. **Corruption / Validation / Edge cases** — table of `Case | Handling`. Be exhaustive.
7. **Test Plan** — bulleted, three tiers: unit / integration / E2E
8. **File-by-File Change List** — every file that's created, modified, or deleted. Line-count estimates.
9. **Open Risks** — table of `Risk | Mitigation`. Codex-flagged issues land here.
10. **Where to Read Next** — pointer to plan, narrative, or related systems

Specs are written against a known implementer (often an agent or the next-PR Claude). They should be self-contained enough that the writer's full conversation context isn't needed to execute them.

## When to write what

- New feature, no code yet → **brainstorm** → **technical spec** → optionally **narrative overview** → **plan** → **implement** → **update `<FEATURE>_DESIGN.md` if one exists**
- Established system, expanding it → **update the system's `<FEATURE>_DESIGN.md`** + write a spec for the specific change
- Bug fix or refactor → no design doc needed; commit message is the doc
- One-off script or tooling → no design doc; comments in the script

## Cross-doc consistency

- Every `<FEATURE>_DESIGN.md` lists its companion technical specs at the top of the changelog
- Every technical spec references its narrative doc(s) in "Where to Read Next"
- Every plan references its spec
- When deferring a feature, name the doc it'll land in (or note that a future doc will be created)

## Don'ts

- **Don't write a design doc for trivial work.** Three-line bug fixes don't need a doc.
- **Don't put implementation details in `<FEATURE>_DESIGN.md`.** That's the spec's job. The design doc covers *what* and *why*, the spec covers *how*.
- **Don't fork the narrative.** If the design changes, update the existing doc — don't create a v2 alongside the v1. Changelog tracks the evolution.
- **Don't leave TBD markers in committed design docs.** If a question isn't answered yet, it belongs in "Open design questions", not as a TBD inline. Open questions are explicit; TBDs are rot.
- **Don't include code blocks longer than ~15 lines** in `<FEATURE>_DESIGN.md`. If you need that much code to explain a design decision, the spec is the right home.
