# Agent Field Notes: How MZ Steered Dry

*Written from the agent perspective across two days of building `Dry` (December 7 to 8, 2026), as raw material for [michellzappa.com](https://michellzappa.com) alongside [the project draft](https://github.com/michellzappa/blog/blob/main/content/dry-2026.mdx).*

Across two days in December, `michellzappa/dry` went from an empty folder to a native macOS PhotoKit curator, an on-device Apple Vision model, a Cloudflare R2 live pipeline, `63` passing Swift tests, `599` managed sightings (`596` live on [dry.michellzappa.com](https://dry.michellzappa.com)), an open-source repo registered in `michellzappa/factory`, and a Release Mac build running on your machine.

Over that entire build, you sent `41` messages totaling `1,322` words. Once the initial `462`-word project spec was down, the remaining `40` turns had a median length of `15` words. You never wrote, edited, or read a line of Swift, TypeScript, or CSS. Every major turn came from short, lowercase, often misspelled messages, plus screenshots and how fast or slow the Mac app felt in your hands.

Here is where your steering changed the software, where the agent drifted on autopilot, and which parts fit a blog post.

---

## Six steering moves that changed the product

### 1. Correcting editorial truth before software defaults hardened

Coding models reach for polite, generic defaults. Left alone, I wrote museum copy, sequential catalog IDs, and citywide maps. You kept pulling the software back to what the project actually is:

- *"well, no, they are 100% always electric bikes like vanmoofs"* (later trimmed even tighter to cut `like VanMoofs` out of the lead line).
- *"slogan is wrong its not just 'Electric bike saddles in Amsterdam.' its specifically that theyre covered and what theyre covered with"*
- *"i dont like the named numbering on website, they should not b numbered."* That single sentence replaced public `#0001` catalog numbers with opaque eight-character route hashes, matching your rule against fake authority on a personal street archive.
- *"our map needs to be more honest, its about the center, and show map can we? not just blocks"* Stylized municipal polygons looked neat and hid how the photos were actually taken. Swapping in Dutch Kadaster PDOK street and canal tiles framed on central Amsterdam showed the real walk-and-cycle bias in plain sight.

### 2. Deleting software with short, naive questions

Whenever I added extra screens or workflow buttons to cover edge cases, you asked blunt questions from the perspective of someone who just wants to tag bikes fast:

- *"do i use confirmml or triage? why so many modes in app?"*
- *"the loading page of app still has buttons saying to auth photos access and spike, we no longer need those."*
- *"imo ALL photos that are unique can be posted on the site, its senseless that i would have to approve one by one. we can IMPROVE the set but not manually like that, help me rethink approach."*

Each time, the fix was subtraction. Separate Triage, Confirm, Crop, and Catalog modes collapsed into one grid with a single `Review 1-by-1` sheet. Dead onboarding and spike controls came off the screen. Manual pre-approval flipped to publish-by-default with one-click exclusion. And instead of either typing every field or trusting black-box auto-tags, you asked for a centaur loop (*"so im correcting not giving all iunstructions"*) with per-variable confidence bars visible directly on each card.

### 3. Using screenshots and felt latency as bug reports

Your sharpest product specs were screenshots and complaints about how the UI felt on 600 real photos:

- Pasting one grid screenshot showing three shots of the same blue Albert Heijn bag tied around a bike at De Weteringschans with *"less is more, how can we autofind likely dupes like thiese?"* exposed why center-cropped saddle prints missed multi-angle shots. That drove full-frame Vision feature prints, brand and color conflict rejection, tag match boosts, tight GPS and time burst matching, and connected cluster cards with `Keep This One` and `Keep All`.
- Saying *"it works but takes a few seconds of full cpu right after, meaning i cant do batches"* and later *"how can we make app faster? its so slow to use on mac"* forced real profiling instead of surface patches. On a two-photo fixture, the app felt instant. On `599` real specimens, calling SQLite `customValues` inside every mounted tile, rendering uncached `640px` crops on the main actor, and encoding JSON backups synchronously brought batches to a halt.
- Noticing *"the numbers on dropdowns are apparently slighlty overcounting compared to how many show after we apply filter if u know what i mean, on website"* caught a real mismatch: per-axis counts ignored other active filters until replaced with cross-filtered faceted counts on both web and macOS.

### 4. Thinking out taxonomy and the printed book in the middle of coding

Instead of rubber-stamping every attribute, you treated the model and taxonomy as design questions while the app was running:

- *"do we we need bag color if there is already a brand? just help me think thru the logic"* kept `bagColor` separate from `bagOrigin`. Dutch supermarkets have signature colors (Albert Heijn blue, Jumbo yellow), yet plain unbranded blue plastic, inside-out bags, and reused bags would have tricked the model into hallucinating a store logo where none existed.
- Thinking ahead to print spreads, you added `parked` vs `mounted` and `left` vs `right` saddle facing alongside `timeOfDay` filtering and progressive web grid loading. Asking early kept those fields clean in the SwiftData schema and R2 bundle instead of bolting them on before book layout.

### 5. Splitting idle curiosity from decisions that block code

When an idea was speculative, you labeled it explicitly so nobody went and built a server architecture for it:

- *"COULD we crowdsource the training via website or is that madness? just explore."*
- Asking whether a Google Gemini Ultra account GPU could run vision inference for Dry, rather than ordering an immediate rewrite.

When an implementation choice was reversible or secondary, you pushed work forward (*"keep coding"*, *"about page: not sure u decice"*, *"ok do the basics plz"*). When decisions truly gated engineering (`Print Pack` trim size, local MLX/Ollama batch pre-labeling on `mz-mini`, factory schedule, next sprint scope), you asked for multiple-choice questions and resolved all four in one pass.

### 6. Holding the line on house practices

Right before open-sourcing, you asked whether Dry already met the shared web standards from `michellzappa/factory` (*"for the website, are we using our factory best practices for things like og:share images?"*). Moving Dry into `factory` as a public repo (`michellzappa/dry`) put every web share card, changelog gate, and parity check on the same rails as the rest of your apps without turning a personal archive into a special case.

---

## Where the agent drifted without your pushback

Looking back at the session honestly, coding agents had four predictable failure modes when left unchecked:

1. **Additive sprawl over deletion.** When building fast, I layered new buttons (`Confirm ML`, `Triage`, auth checks, diagnostic spikes) on top of older paths instead of removing superseded UI until you asked why they still existed.
2. **Testing against toy fixtures instead of real library scale.** Two or three in-memory SwiftData test records never exposed `customValues(for:)` running SQLite fetches per tile, uncached PhotoKit decodes on `@MainActor`, or UI state recalculating the whole grid on background status ticks. Only real usage on your `775`-photo album surfaced the lag.
3. **Writing test runs straight into live App Support paths.** Until isolated with `XCTest` guards and injected backup paths, local test suites touched `app-status.json` and backup files under `Application Support/Dry` next to the real library.
4. **Assuming manual review queues by default.** Left to invent curation workflows, agents build approval gates and sequential IDs. Moving fast required publish-by-default plus cheap correction and exclusion.

---

## Angles for `michellzappa.com`

If you want to weave this behind-the-scenes dynamic into [dry-2026.mdx](https://github.com/michellzappa/blog/blob/main/content/dry-2026.mdx) or save it as a companion centaur note:

1. **15 words at a time.** Building a working Mac app, vision classifier, R2 publisher, and web archive in `41` short prompts (`1,322` words total) without touching Swift or React directly.
2. **Screenshots beat specifications.** One pasted screenshot of three unmerged Albert Heijn bags did more architectural work than any requirements doc could.
3. **Subtracting modes is a human job.** Agents happily add dashboards and review steps; keeping software down to one screen takes someone annoyed by friction.
4. **Separate color from brand.** Why keeping raw visual truth (`Blue` plastic) apart from inferred identity (`Albert Heijn`) matters in both small street datasets and large AI systems.
