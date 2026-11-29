# Linang brand guide

Linang is the product name of the Agricultural Field Data Collection and Farm Monitoring System, used for both the administrator web app and the Flutter field app.

## Name and voice

- **Name:** *Linang*, from the Tagalog root of *linangin*, "to cultivate" (and, by extension, "to develop"). It is short, easy to say in Filipino and English, and covers both halves of the product: working the land, and building up a reliable record of it.
- **Written as:** "Linang" in running text. The wordmark is set in lowercase: *linang*.
- **Tagline:** *Every field, on record.*
- **Personality:** steady, plain-spoken and practical, like a careful extension officer rather than a marketing team. It is confident without being corporate.
- **Voice rules:**
  - Say what the system actually does: record, sync, review, report.
  - Use short sentences and everyday words, because users' comfort with technology varies.
  - Name roles exactly as the system does: Field Enumerator, Farm Operator, Administrator.
  - Never claim partnerships, certifications, statistics or features the system doesn't have.
  - Avoid filler words such as "seamless", "empower", "revolutionise" and "smart farming".

## Logo

**Mark:** three terrace strips stepping up a hillside, right-aligned on a rounded tile, with a square amber point at the top left.

- The terraces stand for the land, and also for stacked records.
- The amber point is the observation being recorded, and it is the same square that dots the *i* in the wordmark.
- The mark is built on a 48-unit grid:

  | Part | x | y | Width | Height |
  |---|---|---|---|---|
  | Tile | 0 | 0 | 48 | 48 (corner radius 11) |
  | Lower terrace | 11 | 31 | 26 | 6 |
  | Middle terrace | 18 | 23 | 19 | 6 |
  | Upper terrace | 25 | 15 | 12 | 6 |
  | Amber point | 11 | 15 | 6 | 6 |

**Wordmark:** *linang* in Instrument Sans at weight 620, outlined, with tracking of −14 units per em.
- The tittle of the *i* is replaced by a square amber point.
- The outlines are vector paths, so the wordmark doesn't depend on the font being installed.

**Variants and colours:**

| Use | Tile | Terraces | Point | Word |
|---|---|---|---|---|
| On paper or white | Forest | Paper | Harvest | Forest |
| On forest or photography (reverse) | Paper | Forest | Harvest | Paper or white |

**Clear space and size:**
- Keep clear space of at least half the mark's width on every side.
- Minimum size is 16 px for the mark alone (favicon) and 24 px tall for the full lockup.

**Don't:**
- Recolour the point.
- Round the terraces.
- Add a leaf, outline or shadow.
- Set the wordmark in a different font.
- Place the forest tile on a forest background (use the reverse variant there).

**Files:**

| Asset | Path |
|---|---|
| Mark | `web/field/static/field/brand/linang-mark.svg` (also the favicon) |
| Wordmark | `web/field/static/field/brand/linang-wordmark.svg`, `linang-wordmark-reverse.svg` |
| Lockup | `web/field/static/field/brand/linang-lockup.svg` |
| Inline web lockup | `web/field/templates/field/brand.html` (inherits `currentColor`) |
| Flutter widgets | `LinangMark`, `LinangWordmark` in `mobile_app/lib/brand.dart` |

## Colour

The palette is split 60 / 30 / 10: paper / forest / harvest amber. Forest and amber come from the land itself: the deep green of a growing paddy and the gold of grain at harvest.

| Role | Token (web) | Flutter | Hex | Notes |
|---|---|---|---|---|
| Primary | `--linang-forest` | `LinangColors.forest` | `#163C2D` | Headings, sidebar, brand ink. 11.3:1 on paper |
| Primary, deep | `--linang-forest-900` | `forest900` | `#0E2A1F` | Photo scrims, pressed states |
| Primary, hover | `--linang-forest-700` | `forest700` | `#24523F` | Links, hover |
| Primary, tint | `--linang-forest-100` | `forest100` | `#DFE9E1` | Selected rows, quiet fills |
| Secondary | `--linang-paddy` | `paddy` | `#5D8A3C` | Growth and positive data only. 4.1:1 on white, so use it for large text and graphics only |
| Accent | `--linang-harvest` | `harvest` | `#E7AD35` | Primary actions and the brand point. Forest on amber is 6.1:1 |
| Accent text | `--linang-harvest-600` | `harvest600` | `#9B6500` | Kickers and the focus ring. 4.5:1 on paper |
| Accent, tint | `--linang-harvest-100` | `harvest100` | `#F8E8BF` | Text selection, warning fills |
| Neutral, paper | `--linang-paper` | `paper` | `#F5F6F0` | Page background |
| Neutral, paper 200 | `--linang-paper-200` | `paper200` | `#E9EDE3` | Recessed surfaces |
| Neutral, ink | `--linang-ink` | `ink` | `#18231E` | Body text |
| Neutral, ink muted | `--linang-ink-muted` | `inkMuted` | `#5A665F` | Secondary text. 5.5:1 on paper |
| Neutral, line | `--linang-line` | `line` | `#D8DED6` | Hairlines |
| Neutral, line strong | `--linang-line-strong` | `lineStrong` | `#9CA89F` | Input borders |
| Success | `--color-success` | `success` | `#276643` | |
| Warning | `--color-warning` | `warning` | `#8A5A00` | |
| Danger | `--color-danger` | `danger` | `#9F2F2F` | |
| Info | `--color-info` | `info` | `#2D5D7B` | |

Every semantic colour reaches at least 5.9:1 on white. Never rely on colour alone to carry meaning: pair it with a label or an icon.

## Typography

| Role | Typeface | Web token |
|---|---|---|
| Brand, display, headings, app bar | Instrument Sans 600, letter-spacing −0.02 to −0.03 em | `--font-display` |
| Body and interface | Segoe UI Variable / system UI on the web; Roboto (platform default) on Android | `--font-ui` |

Instrument Sans is licensed under the SIL Open Font License 1.1 and is self-hosted:
- Web: `web/field/static/field/fonts/instrument-sans.woff2`, a Latin subset of the variable font, weights 400 to 700.
- Flutter: `mobile_app/assets/fonts/InstrumentSans-{Regular,SemiBold}.ttf`.

**Web scale:**
- Text sizes: 12, 14, 16, 18, 22, 28 and 36 px (`--text-xs` to `--text-3xl`).
- Display: `clamp(2rem, 1rem + 2.4vw, 3.25rem)`, which is 32 to 52 px.
- Body: 16 px with a line height of 1.5 to 1.6. Don't set body text below 14 px.

## Space, layout and shape

- **Spacing:** 4 px base: 4, 8, 12, 16, 24, 32, 48, 64 and 96 px (`--space-1` to `--space-9`).
- **Page gutter:** `--gutter: clamp(1.25rem, 3.4vw, 3.5rem)`. Use it for every outer edge on a page so that edges line up.
- **Breakpoints:**
  - Sign-in page: 36rem phone, 60rem tablet and stacked layouts, 68rem narrow laptop.
  - Signed-in pages have three tiers, defined at the end of `workspace.css` and `admin.css`. Don't add others for one page.
    - 68rem and up, laptop: fixed sidebar, tables, side-by-side panes.
    - 48rem to 68rem, tablet: top bar with a navigation drawer, 44 px targets, two panes where they fit.
    - Below 48rem, phone: one task per screen. Tables become rows, secondary sections fold, and primary actions dock at the bottom.
    - Under 30rem tall, nothing is docked or sticky.
  - `app_shell.js` supplies the shared behaviour: the drawer, `data-collapse` sections, `data-limit` lists and `data-toggle` panels. All of them stay open without JavaScript.
- **Content width:** the sign-in page uses `--gutter`. Signed-in pages use `--app-content` (80rem maximum) and `--app-gutter: clamp(1.25rem, 3vw, 3rem)`, so workspace pages and record screens share the same edges.
- **Shape:** square-cut geometry, after the logo.
  - Radii: 6 px for small controls, 10 px for inputs and buttons, 16 px for panels.
  - Avoid pill shapes except for status chips.
- **Elevation:** signed-in surfaces are flat: white planes with a 1 px line and a 12 px radius (`--radius-md`). Shadows are kept for things that float, such as the selected segment in a tab group.
  - Prefer hairlines to shadows.
  - No glows, glassmorphism or decorative gradients. A dark scrim over photography is allowed when text sits on the photo.

## Iconography

- Line icons on a 24 px grid with 1.6 to 1.7 px strokes and round caps, in the style of Lucide (as in the sidebar).
- Icons sit beside a text label. An icon-only button needs an accessible name.
- No emoji. Don't decorate a heading with an icon.

## Photography

- **Subjects:** real Philippine farmland and the people working it, such as terraces, paddies, planting, harvest and field checks.
- **Light:** natural daylight with true greens. No heavy filters, no stock "farmer holding a tablet" scenes, and no AI-generated imagery.
- **Composition:** crop toward people at work. Keep the bottom third quiet enough to hold a forest scrim and text.
- **Licensing:** use openly licensed or owned images only, credit them on the page, and store them locally in WebP plus JPEG at two widths.
- **Current image:** *Nagacadan Rice Terraces* by Shubert Ciencia, CC BY 2.0, cropped. The credit appears on the sign-in page.

## Components and states

| Component | Rest | Hover | Focus | Active | Disabled / busy |
|---|---|---|---|---|---|
| Primary button | Amber fill, forest text, ≥ 46 px tall (50 px on sign-in) | Lighter amber, darker border | 3 px harvest-600 outline, 3 px offset | 1 px press | 48 % opacity; busy shows "Signing in…" with a progress cursor |
| Secondary button | Forest tint fill, forest text | Forest border | Same as primary | Same as primary | Same as primary |
| Input | White fill, line-strong border, 46 to 48 px tall, label above | Forest-700 border | Forest border with a 3 px forest ring at 12 % | — | Error: danger border, message below the field |
| Navigation item | Muted on forest | 7 % white fill | Harvest outline | — | Current page: 12 % white fill, an amber bar on the left (under the item on phones) and an amber icon |

- **Touch targets:** at least 44 × 44 px.

### Signed-in page patterns

- **Page header** (`.page-head`): eyebrow (date, context or breadcrumb), title, an optional one-line intro, and actions on the right. Record screens follow the same pattern: list pages use a "Records" eyebrow, and edit pages use the breadcrumb.
- **Metric strip** (`.metrics`): one surface divided by hairlines. It is never a row of separate cards. At most one metric is marked priority (amber top rule and amber value), and only when something is waiting.
- **Surface** (`.surface`, `.surface-head`, `.surface-body`): a titled list or chart with at most one link in its header.
- **Status label** (`.status`): a tinted label with a dot and the status name, so colour is never the only signal.
- **Segmented tabs** (`.segmented`): for switching status within one queue.
- **Charts:** single series in forest, values written next to every bar, rows sharing one track (CSS subgrid) so lengths compare honestly, and kilograms and sacks kept in separate charts. Status splits use the semantic colours with a labelled legend.
- **Record screens** (every admin add and change page, from `web/field/templates/admin/change_form.html`):
  - **Header:** breadcrumb, title, then a **summary strip** (`.record-facts`) of up to three facts the form doesn't show, such as crop status, last field visit, GPS quality or last sign-in. It uses the metric-strip construction. A fact that needs attention gets a warning icon and warning-coloured note, never colour alone. Add pages show a one-line intro instead.
  - **Body:** the form (at most 46rem) beside a **rail** of related records (`.record-rail`, 17 to 22rem): the farm's saved location and crops, a crop's activity, a farm's other activity, or a person's farms. Below 68rem the rail drops under the form.
  - **Form:** one surface. Each section's heading and note sit above its fields. Related short fields share a row (name and area, planting and harvest dates). Fields that can't change after saving (a crop's farm, an activity's farm and author) leave the form and appear in the summary strip. Dates use the native date picker.
  - **Actions:** the save bar sticks to the bottom of the viewport. It holds one primary button named for the action ("Add farm", "Save changes") and Cancel, and says "Unsaved changes" once something is edited. Delete is never in the save bar: it sits in its own block under the form, with a sentence on what happens.
  - Each admin supplies its strip and rail through `record_facts()` and `record_panels()` in `web/field/admin.py`.
- **Motion:** 160 ms for state changes and a single 640 ms entrance. All of it is disabled under `prefers-reduced-motion`.

## Where the tokens live

- **Web:** the top of `web/field/static/field/workspace.css`, which every page loads.
  - The older names (`--forest`, `--harvest`, `--paper`, and so on) are kept as aliases.
  - `admin.css` maps the same values onto Django admin variables.
- **Flutter:** `mobile_app/lib/brand.dart`, which defines `LinangColors`, `linangTheme()`, `LinangMark` and `LinangWordmark`. Shared field-app parts (status label, surface, sync strip pieces, form sections, the farm glyph) live in `mobile_app/lib/ui.dart`.

### Field app patterns

- **Sign-in** is the one screen that shows photography: the Nagacadan terraces fill the upper two thirds, and the form sits on a paper sheet whose top edge steps up like the mark's terraces, with the amber point on the lowest step. The photo credit stays on the sheet.
- **Page head:** forest, with the page title in Instrument Sans and the **sync strip** under it on forest 900. The strip always says, in words, what the phone is doing with the user's records (syncing, up to date, offline, server not reachable, session expired, items to check) and offers *Sync now* (or *Sign out* when the session has expired).
- **Farm glyph:** the mark's terraces on a forest-100 tile. Its amber point appears only when the farm has work on the phone that hasn't synced, always alongside a written status.
- **Primary action:** one amber button floating above the bottom navigation, in thumb reach. Forms pin their save button in a bar at the bottom.
- **Navigation:** two destinations, *Farms* and *Outbox*. The outbox splits *Needs your attention* from *Waiting to send*.
- **Preview in a browser:** `flutter run -d chrome -t lib/preview_main.dart` opens sample data without a server (`?screen=signin`, `?role=operator`, `?net=down|expired|failed`, `?empty=1`).

Change a value on both platforms in the same commit.
