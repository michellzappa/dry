# 07. Web style guide

The public archive at `dry.michellzappa.com` is an exhibition: a catalog on a wall, not a web app. This file is the single source for how its pages look. Every new page, control and Worker-rendered template follows it. A pattern that this file does not cover is added here first, then built.

The tokens and component classes live in [web/app/globals.css](../web/app/globals.css). The Worker-rendered specimen pages load the same stylesheet, so the classes below work in `web/worker/index.js` too.

## Principles

1. **Paper, ink, hairline.** The page is paper (`--bg-paper`), text is ink, and structure is a 1px hairline (`--line-hairline`). No shadows, no gradients, no pills. Corner radius is 0, or 2px (`rounded-sm`) on plates and their frames.
2. **The bags carry the color.** The interface stays neutral so the photographs and bag swatches stand out. `--accent-blue` marks focus rings and links only, never a fill.
3. **Two voices.** Inter (system sans) speaks for names, headings and prose. Mono caps speak for metadata, labels, counts and commands, like a wall label.
4. **Controls read like a catalog index, not a web form.** A label sits over a value on a rule. No boxed inputs, no system chevrons, no filled buttons.
5. **State is a rule or a mark, not a fill.** An active filter darkens its rule. A chosen option gets a rule under it. An on toggle fills its square.
6. **Numbers are tabular.** Counts and dates use `mono-meta` so columns line up.

## Tokens

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `--bg-paper` | `#f6f5f1` | `#0f172a` | Page ground |
| `--bg-surface` | `#ffffff` | `#172235` | Plate frames, panels, menus |
| `--ink-primary` | `#181816` | `#f1f5f9` | Text, active rules |
| `--ink-muted` | `#63625c` | `#94a3b8` | Secondary text, labels, idle controls |
| `--line-hairline` | `#e3e1d9` | `#29374d` | Every rule and frame |
| `--accent-blue` | `#1c4e80` | `#60a5fa` | Focus ring, links |

Never add a color next to these. A new need is a new token in both modes.

## Type

| Role | Class | Spec |
| --- | --- | --- |
| Page title | `text-2xl sm:text-3xl font-semibold tracking-tight` | One per page |
| Eyebrow | `.eyebrow` | Mono caps, 11px, 0.14em tracking, muted. Above a title or a stat |
| Section title | `.section-title` | Sans caps, 14px semibold, muted |
| Body | `text-sm leading-relaxed` | Muted for intros, ink for content |
| Caption | `text-xs` | Plate captions; name in ink, rest muted |
| Metadata | `.mono-meta` | Dates, counts, IDs |

## Controls

Use the shared class or component. Never restyle a control inline with Tailwind utilities.

| Control | Class or component | When |
| --- | --- | --- |
| Index field | `<IndexSelect>` (`web/components/ui/IndexSelect.tsx`) | Pick one value from a long list: archive filters, sort |
| Choice | `.choice` + `aria-pressed`, count in `.choice-count` | Pick one of a short visible set: map districts, About cluster mode |
| Toggle | `.toggle` + `aria-pressed` | Turn a view setting on or off: bag colors on pins, neighborhood outlines, dark map |
| Action | `.action` | A command that changes the view or moves on: Load more, Fit sightings, Previous, Next |
| Text action | `.text-action` | A secondary or undo command: Clear filters, Clear selection, Show all |

### Index field

- A mono caps label (`.index-label`) over a native `<select>` on a hairline rule, with a thin custom caret.
- The empty option reads `All (count)`. The label names the axis, so options never repeat it ("All", not "All neighborhoods").
- Idle value is muted. A field with a filter set is ink with an ink rule, so active filters show at a glance.
- Keep the native element. It gives keyboard, screen reader and mobile picker behavior for free.
- Fields sit in a grid (`grid-cols-2 sm:grid-cols-3 lg:grid-cols-6`) between two hairlines, with the result count and Clear filters on one line below.

### States

- Hover: rule or border goes to ink.
- Focus: 2px `--accent-blue` outline, 3px offset, on every control.
- Disabled: do not show the control. Hide a facet with no values.

## Surfaces

- **Plate:** 4:5 image in a 1px hairline frame, `rounded-sm`, surface ground. Caption below, never on the image.
- **Panel:** hairline border on surface ground, `rounded-md` at most, for the map frame, sidebars and stat blocks.
- **Bars:** filter and control bars sit between `border-y` hairlines on the paper, not in a panel.

## Copy

- Public copy goes through `~/.claude/skills/humanizer`, uses no em dashes, and takes every count from the bundle.
- Control labels are one or two words in sentence case. Mono caps come from CSS, never from typing in capitals.
- Empty states and errors are one short sentence.
