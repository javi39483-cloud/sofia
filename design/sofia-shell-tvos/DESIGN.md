# SofIA Shell — redesign prototype inspired by the TV interface language

Status: **staging prototype only.** Nothing in `E:\genesis\build\config` or any
product path was written. All files live in `E:\genesis\design\sofia-shell-tvos\`.
No builds, QEMU or git were run. A product build was running elsewhere; this
proposal is read-only against the current Shell.

Date: 12 December 2026.

Deliverables in this folder:

| File | Role |
|---|---|
| `prototype-shell.html` | Interactive prototype (keyboard + mouse focus, shelf, grid, live clock, tier switch, Modo TV toggle) |
| `prototype-desktop.png` | 1280x800 capture, High tier, focus mid-grid |
| `prototype-shelf.png` | 1280x800 capture, High tier, focus on a shelf card |
| `prototype-basic.png` | 1280x800 capture, `?tier=basic`, flattened |
| `capture.py` | Playwright/Chromium capture script (re-runnable) |
| `prototype-*-small.png` | 640px downscaled copies used for the visual self-check in §8 |

Tool used for captures: **Playwright (Python) + headless Chromium**, viewport
1280x800 exactly. Interaction was driven deterministically through
`window.SofiaProto.setFocus(zone, idx)` after the same code path the arrow
keys use (`move()`), so the captures show a real reachable focus state, not a
painted mock.

Skills applied (loaded this session):

- **impeccable**: audit the incumbent first, preserve product truth and brand
  tokens, verify at shipped size, one critique iteration from a real look.
- **frontend-design** (`systematic:frontend-design`, Module C mindset):
  existing system wins. SofIA tokens, Spanish copy, windowed Shell framing and
  app set are inherited; novelty is confined to the focus system and layout.
- **apple-design**: springs over fixed tweens where interruption matters,
  response on press (not release), spatial consistency, optical sizing
  (tracking and label weight change with size), translucent material kept
  functional and tier-gated, reduced-motion and reduced-transparency paths.
- **animate** (Emil Kowalski principles): gate first. Focus movement is a
  high-frequency action (tens of times a day), so its motion is
  near-imperceptible and fast (180 ms), transform/opacity only, strong
  ease-out, never `ease-in`, no animation on the launch commit itself beyond
  the existing press dip. Purpose named per motion in §5.

Scene sentence (forces the design): a person on a sofa, remote or keyboard in
hand, 2 to 3 m from a TV or office monitor in a dim room, opens the SofIA
Shell window and must answer in one glance: where is the focus, what will I
open, and how do I get out. One scaled, glowing card says all three.

Naming rule honoured: no visible string in the prototype or this document uses
the literal redundant brand form; the product name appears only as "SofIA".

## 1. Current Shell audit (measured from `main.qml`)

Window: frameless, stays-on-top, 920x740, centred (lines 13-21). It is a
**window**, not a fullscreen TV surface. That single fact shapes §7.

### What already aligns with the TV language (keep)

| Incumbent piece | Where | Why it already reads TV-like |
|---|---|---|
| Gradient header band, brand blue to violet | lines 528-538 (`#388CF8` → `#7A3FF2`) | One identity wash at the top, calm dark body below. The prototype keeps this family and extends it into the ambient background. |
| Clock/date hero at top right, large tabular time | lines 575-587, 26 px bold | Exactly the "glanceable from the sofa" cue. Kept, live in the prototype. |
| Tile-S avatar, white tile, violet bold "S" | lines 550-559 | Reads perfectly at 48 px; continuity anchor. Kept in the top bar. |
| Dark card surfaces `#1F2739` on `#E8171E2E` shell | lines 50-56, 519-526 | Ambient dark, low glare. The prototype deepens the gradient but keeps the surface tokens. |
| Segmented switch with sliding gradient pill, 140 ms `OutCubic` | lines 613-681, slider 617-625 | Spatial consistency already present; motion budget already sane. |
| Press dip on tiles, `scale 0.97`, 120 ms | lines 827-828 | Correct apple-design response: feedback on press-down. Kept verbatim in the motion spec. |
| Search field grabs focus on open; Down moves into the grid | lines 515-516, 716-718 | A keyboard path exists in embryo. The redesign completes it (see clashes). |

### What clashes (the redesign targets these)

| Clash | Evidence | Consequence |
|---|---|---|
| Small, dense tiles: 120x118, radius 18, icon well 56x56, label 13 px, cell 136x134 | lines 804-884 | At desktop density this is a launcher grid; at TV distance the labels and the current-item tint (`#2A3B66` + 2 px `#6AA6FF` border, lines 823-826) are the only focus cue and they are thin. Focus must become **scale + ring + label emphasis**, not colour alone. |
| Mouse-first interaction | hover tint lines 823-824, click-to-launch 876-881 | Hover and keyboard focus are two different systems; a keyboard user gets a border, a mouse user gets a tint. The redesign unifies them: hover *is* focus (prototype `mouseenter` sets the same focus state). |
| No visible keyboard focus path across regions | search → grid via Down only (716-718); segmented and chips are mouse-only items with no key handlers; tiles rely on `GridView.currentIndex` | A remote/keyboard user cannot travel header → shelf → grid → segmented predictably. §4 defines one 2D focus road. |
| No shelf concept | single flat `GridView` (804) | Everything competes at one size. The TV language separates "suggested now" (large, wide) from "everything" (grid). |
| Gradient band is a hard strip, 104 px tall, then flat dark | lines 528-538 | The band ends abruptly; there is no ambient depth behind the content. §4 replaces the strip with a deep gradient plus a focus-following radial glow (High tier). |
| Density is desktop-only | 920x740 window, ~6 columns at 136 px | Correct for a window, wrong for fullscreen. §7 resolves this with an optional Modo TV instead of forcing fullscreen density on a window. |
| File results and quick panel are separate rectangles competing with the grid | lines 898-1007, 1011ff | They work, but visually they are peers of the grid. The redesign keeps their function and demotes their chrome (same card token, no new colour). |

## 2. Brand tokens (inherited, unchanged)

From `design/login-logo/DESIGN.md` §2 and shell lines 50-56:

| Token | Hex | Role in this proposal |
|---|---|---|
| Brand blue | `#388CF8` | Gradient stop 1, focus ring family, search focus border |
| Brand violet | `#7A3FF2` | Gradient stop 2, tile-S glyph, selected segment |
| Classic pink | `#FF5F9E` | Gradient stop 3 (shelf accents only; never under small white text, §6) |
| Card surface | `#1F2739`, border `#2B364E` | Grid tiles |
| Focused surface | `#2A3B66`, ring `#6AA6FF` | Focused tile (incumbent values, promoted) |
| Text | `#FFFFFF` / `#B8C2D9` / `#8FA0BE` | Primary / secondary / faint on dark |

Contrast (WCAG relative luminance, computed this session): white on card
14.92:1, secondary `#B8C2D9` on card 8.35:1, faint `#8FA0BE` on shell bg
6.87:1, white on focused surface 10.96:1, focus ring `#6AA6FF` on card
6.05:1. All pass AA for text and AA non-text for the ring. White on pure
brand pink is 2.84:1 and on brand blue 3.35:1: graphics and large titles
only. Shelf cards therefore sit on a darkened gradient stop (see §6); the
prototype applies a bottom dark overlay so subtitles never sit on raw pink.

## 3. Trait translation table

Inspiration, not copy: the interaction and visual *language* of a TV
launcher (focus grid, shelf, ambient dark, scale-on-focus) re-expressed with
SofIA's own gradient, tile-S avatar, own-art SVG glyphs and Spanish labels.
No platform logos, marks or proprietary assets are used anywhere.

| TV trait (generic) | SofIA adaptation | QML mechanism (Qt5) | Tier |
|---|---|---|---|
| One clear focus, everywhere | Focus is a single state shared by keyboard, mouse hover and touch press; the focused card scales, rings and bolds its label | `FocusCard.qml` with `focused` bool; `Behavior on scale`; grid delegates bind to `GridView.isCurrentItem \|\| hovered` | All tiers (scale reduced on Basic, §5) |
| Scale-on-focus | Grid 1.06, shelf 1.06, origin at card centre so neighbours do not jump | `scale` + `Behavior on scale` (existing press `Behavior` at line 828 is the pattern) | Balanced/High 1.06; Basic 1.02 (ring carries focus) |
| Shelf row of large wide cards | "Sugeridas": Calculadora, Notas, Reloj, Archivos, Ajustes, Fotos as 230x128 wide cards with own glyph, name + one-line description | New `ShelfRow.qml`: horizontal `ListView`, `contentX` parallax by focus offset (see motion) | All tiers (gradient fill; Basic flattens to card token) |
| Ambient dark background | Deep blue-violet gradient (`#0E1527` → violet-tinted), never flat black | Root `Rectangle` with vertical `Gradient`; incumbent shell colour becomes the gradient base | All tiers (static) |
| Glow follows focus | A soft radial halo in the focused app's accent colour sits behind the focused card; colour comes from the app model, not from any platform palette | High: one `ShaderEffect` radial-falloff quad (or a large blurred `Rectangle` with `layer.enabled` on the focused delegate only), position bound to the current item centre with a 300 ms `Behavior on x/y`. Balanced: halo opacity 0.18 static. Basic: absent | High only (animated); Balanced static faint; Basic none |
| Glossy poster cards | SofIA-gradient shelf cards; grid tiles stay calm card surfaces so the shelf remains the "hero" row | Shelf delegate gradient `#388CF8/#7A3FF2/#FF5F9E` family darkened per §6; grid tiles `#1F2739` | All tiers; Basic shelf uses flat `#1F2739` + accent glyph chip |
| Minimal top bar | Tile-S + "Aplicaciones y ajustes rápidos", centred search pill, live clock/date, user avatar, close × | Restructure header row (lines 546-610) into `TopBar.qml`; clock logic (lines 58-72) unchanged | All tiers |
| D-pad / arrow navigation | Arrows travel shelf ↔ grid ↔ top bar on one road; Enter opens; `/` focuses search; Esc exits focus then window | `Keys.onPressed` on the root item dispatching to `moveFocus(dx,dy)`; `GridView`/`ListView` keep `currentIndex` in sync (existing `grid.currentIndex` pattern, lines 87, 878) | All tiers (motion differs, road identical) |
| Press feedback | Card dips to 0.97 on press-down, commits on release/click | Existing delegate behaviour (lines 827-828, 872-882), kept | All tiers |
| Parallax shelf | Shelf content shifts a few px opposite the focus travel so the row feels deep, without hiding cards | `Behavior on contentX` with small clamped offset driven by current index; disabled under reduced motion | Balanced/High; Basic: no offset |

## 4. Layout specification

Prototype geometry (1280x800 capture; QML values in parentheses are for the
920x740 window, scaled by the same ratios):

- **Window frame.** The Shell stays a window: rounded 24 px shell card
  (incumbent line 522), 24 px desktop margin visible in the capture so the
  "window on a desktop" truth is never hidden. Modo TV (§7) removes the
  frame on purpose and on user request only.
- **Top bar (~64 px).** Tile-S 48x48 radius 16 (incumbent), brand stack,
  centred search pill (radius 23, height 46; incumbent search rectangle
  lines 692-720 becomes the pill), clock/date right-aligned, avatar 44 px,
  close × 44 px (incumbent lines 589-609). In Modo TV the search pill and
  avatar stay; nothing else is added.
- **Segmented switch.** Kept as-is (lines 613-681), height 40, gradient
  pill. It gains arrow-key reachability (Left/Right when the top bar row is
  focused) instead of mouse-only items.
- **Shelf ("Sugeridas").** Section label 13 px letterspaced uppercase in
  faint text; cards 230x128 radius 20, gap 16, horizontal scroll with
  clipped edges. Card content: glyph chip 52x52 radius 16 (dark chip, white
  own-art glyph), name 18 px bold, description 12.5 px. Accent gradient per
  app from the SofIA family, darkened at the bottom stop (§6).
- **Main grid ("Todas las aplicaciones").** Tiles **164 px wide, 158 px
  tall, radius 20** (up from 120x118 radius 18), gap 16, icon well 64x64
  radius 18, label 14.5 px (16 px bold when focused). 18 apps in the
  prototype use the real v1 set plus system apps visible in the polish
  captures (Archivos, Ajustes, Fotos, Calculadora, Notas, Reloj, Firefox,
  Terminal, Descubrir, Ayuda, Calendario, Música, Videos, Mapas, Editor de
  texto, Visor de documentos, Cámara, Accesibilidad). In QML: `cellWidth`
  180, `cellHeight` 174 at window size (tile 164 inside the cell, focus
  scale needs the spare 16 px so scaled cards never touch neighbours).
- **Ambient layer.** One radial glow quad behind the content (§3), centred
  on the focused card, diameter ~720 px in the prototype, tinted with the
  focused app's accent at low opacity. It is decoration behind chrome,
  never under text: cards remain opaque, so text contrast is unaffected.
- **Hint bar (prototype only).** The bottom key hints and tier switcher in
  the HTML are prototype scaffolding, not product UI. In QML the only
  addition is a one-line focus readout for screen readers (§6), visually
  hidden or minimal.

## 5. Motion specification

Gate (animate skill): focus travel happens tens of times a day. Approved
purpose: **state indication** (where am I) + **feedback** (the interface
heard me). Near-imperceptible budgets apply. Launch commit gets no entrance
animation; the incumbent instant launch + quit stays.

| Motion | Where | Curve / tool | Duration | Notes |
|---|---|---|---|---|
| Focus scale + ring + label weight | Grid and shelf cards | Strong ease-out `cubic-bezier(0.23,1,0.32,1)` in CSS; QML `NumberAnimation { easing.type: Easing.OutCubic }` on `scale`, or `SpringAnimation` (spring 3, damping 0.9) where interruption mid-travel must carry velocity | 180 ms | Interruption rule (apple-design §3): retarget from the *current* on-screen scale, never restart from 1.0. QML `Behavior` does this naturally. |
| Press dip | Cards, chips, close | Existing incumbent: `scale 0.97`, 120 ms `OutCubic` (lines 827-828) | 120 ms | Feedback on press-down, commit on release. |
| Shelf parallax | `ShelfRow.contentX` | Ease-out, offset clamped to ±12 px from focus index delta | 220 ms | Slight translate only; never hides the focused card. Off on Basic and under reduced motion. |
| Ambient glow travel | Glow quad x/y + colour | Ease-out on position; colour cross-fade | 300 ms position, 200 ms colour | Colour is the focused app's model accent, bound not animated through hues. |
| Segmented pill slide | Lines 617-625 pattern | Incumbent `OutCubic` | 140 ms (incumbent) | Unchanged. |
| Grid scroll-to-focus | `GridView` | Incumbent `highlightMoveDuration: 120` (line 814) | 120 ms | Unchanged; `ensureVisible` on shelf equivalent. |
| Window open | Shell entrance | **None beyond a fade** | ≤150 ms opacity only | Frequency is high (every launch); a zoom would be decoration on a daily action. |

Never: `ease-in` on UI, `scale(0)` entrances, keyframe restarts on rapidly
re-fired focus moves, layout-property animation (`width/height` tweens),
hover motion without a fine-pointer gate in the HTML (prototype uses
`mouseenter` focus, which is state, not a hover flourish).

Reduced motion (apple-design §14): when the user setting is on, scale and
parallax are dropped entirely; focus change becomes an instant ring +
opacity cross-fade ≤150 ms. In QML: one `reduceMotion` property on the root
(set from the appearance settings the spec already promises) swaps durations
to 0 and forces the cross-fade path. The HTML prototype implements the same
via `prefers-reduced-motion`.

## 6. Accessibility

- **Focus legible at distance.** Focus is never colour alone: scale (1.06)
  + 2 px ring in `#6AA6FF` (6.05:1 on card) + label bolding and +1.5 px.
  Even in Basic tier (scale 1.02, no shadow) the ring + bold label remain.
- **Large text option.** Labels scale with the focused state; a system
  text-size setting must scale tile label px sizes and re-flow the grid
  (`cellWidth` from label metrics, not a fixed constant) so nothing clips.
  Optical sizing: tracking stays near 0 at label sizes, headings −0.01 em;
  the prototype clock uses tabular numerals.
- **Shelf text contrast.** Pure pink `#FF5F9E` under white small text is
  2.84:1 (fail). Shelf cards therefore darken toward the bottom stop where
  the description sits; the implementer must verify the *effective* stop
  under the description text reaches ≥4.5:1, or move the description onto
  the card token. Large card titles on pink (3.35:1 blue / 2.84:1 pink)
  pass only as large text/graphic, which is how the prototype uses them.
- **Screen reader road.** Every focusable card exposes its name; the
  prototype announces `Foco: <aplicación>` in a polite live region. In QML:
  `Accessible.role/name` on `FocusCard`, and the segmented switch keeps
  tab semantics. Search keeps its placeholder and label.
- **Keyboard completeness.** Arrows move, Enter opens, `/` searches, Esc
  first leaves text/focus then quits (incumbent Esc-to-quit at lines
  466-470 and grid 888 must be sequenced so Esc from search does not kill
  the window instantly; the prototype blurs search first).
- **Touch/pointer.** Hover mirrors focus only with a fine pointer; press
  dip works for touch. Minimum target: grid tile 164 px and shelf card
  230x128 far exceed 44 px guidance.
- **Reduced transparency.** If the system asks for it, the top bar and
  segmented surfaces go solid (they already nearly are); no content depends
  on translucency.

## 7. Windowed Shell vs fullscreen: recommendation

**Recommendation: keep the windowed Shell as the default; add an optional
"Modo TV" fullscreen focus mode.** The incumbent is a 920x740 frameless
window (lines 13-21) invoked over the desktop; forcing TV density (huge
tiles, few per row) on that window would bury the desktop workflow the
Shell exists to serve, and the polish captures show a working desktop
launcher, not a 10-foot UI.

- **Default (windowed):** exactly §4 geometry. At 920 px wide the grid
  shows ~5 columns of 164 px tiles with scroll; the shelf scrolls
  horizontally. Density is desktop-honest, focus is TV-legible.
- **Modo TV (opt-in toggle):** `Window.visibility` fullscreen, tiles grow
  to ~190 px+, shelf cards taller, top bar shrinks to time/search/avatar,
  hint bar disappears. The prototype's "Modo TV" button demonstrates the
  frame removal and enlargement. Entry points: the top-bar button, and
  automatically when the window is maximised on a TV-class display is
  **not** recommended (surprise mode switches break spatial trust);
  make it an explicit user choice persisted in settings.
- Both modes share one focus road, one component set and one tier system;
  only metrics change. Esc exits Modo TV back to the window before it
  quits the Shell.

## 8. Visual self-critique (per screenshot, viewed)

I viewed 640x400 downscaled copies of each capture (full-size 1280x800 PNGs
are the deliverables; the inline viewer omits oversized originals). One
iteration was made after the first look (bullets marked *fixed*).

**`prototype-desktop.png` (High, focus mid-grid on Ayuda).**
Verdict: **PASS with notes.** Reads as TV-language yet SofIA: ambient dark,
gradient shelf, one scaled ringed card with bolder label, minimal top bar
with live clock. Focus is legible without squinting. Notes: (1) the ambient
glow behind the focused card is subtle to the point of invisibility in this
state, the ring + scale carry the focus (acceptable restraint, but the
"glow follows focus" trait is weaker than intended); (2) only two grid rows
fit above the fold at 1280x800 windowed size, the rest scrolls, which is
honest window behaviour but means desktop users will scroll for apps 13-18;
(3) *fixed:* the date rendered "12 De Diciembre" (CSS capitalize) — now
"Sábado 12 de diciembre"; (4) glyph wells on grid tiles are calm and
consistent, shelf glyph chips were low-contrast white-on-white and are now
dark chips (*fixed*).

**`prototype-shelf.png` (High, focus on the Notas shelf card).**
Verdict: **PASS with notes.** Shelf scale + ring read clearly, the violet
halo around the focused shelf card is faintly visible, parallax is implied
by the row framing. Notes: (1) *fixed:* shelf subtitles sat on raw pink
(Reloj) at 2.84:1; the darkened bottom stop raises effective contrast,
though the implementer must still verify ≥4.5:1 at the text stop (§6);
(2) shelf card titles are large enough for the pink/blue stops, descriptions
are the risk surface, as flagged; (3) the shelf row clips at the right edge
(Ajustes partially cut) which correctly signals horizontal scroll.

**`prototype-basic.png` (`?tier=basic`, focus mid-grid).**
Verdict: **PASS.** Flattening works: no shadow, no glow, no ambient quad,
transitions off; ring + bold label still locate focus instantly. It reads
plainer, not broken, which is the §2.1 point ("bonito en equipo básico").
The shelf keeps its gradients in Basic (flat colour, no effects), matching
the tier table.

Density question answered across all three: at TV distance the density is
right; at desktop-window size it is sparse by design. That tension is real
and is resolved by §7 (windowed default + opt-in Modo TV), not by shrinking
tiles back to 120 px.

Could not check: QML rendering of any of this (staging forbids product
writes and builds), llvmpipe performance of the glow shader on a 2 GB
machine, physical TV distance viewing, and screen-reader output in the real
Shell. The HTML prototype's keyboard road was exercised through the same
`setFocus/move` code the captures use.

## 9. Integration map for the implementer (exact `main.qml` regions)

No step below was executed; this is the rewrite plan for a later task.

1. **Root tokens (lines 50-56).** Add: `focusRing #6AA6FF`, focused surface
   `#2A3B66`, tier enum (`basic|balanced|high`, detected per §2.1 and
   overridable in Ajustes → Apariencia), `reduceMotion` bool. Existing
   brand tokens unchanged.
2. **Shell card + header band (lines 519-538).** Replace the 104 px gradient
   strip rectangle with the deep ambient gradient filling `shellCard`;
   keep radius 24 and border. The brand gradient survives as the shelf and
   avatar accents, not as a hard band.
3. **Header row (lines 546-610).** Extract to `TopBar.qml`: tile-S
   (550-559), brand stack (561-571), clock/date (575-587, logic lines
   58-72 untouched), close button (589-609), plus search pill and avatar.
   Add the Modo TV toggle button beside close.
4. **Segmented switch (lines 613-681).** Keep geometry and 140 ms pill
   animation; add Left/Right key handling when the top-bar row has focus,
   and `Accessible` tab semantics.
5. **Search (lines 692-720).** Restyle as the pill (radius 23); keep
   `onTextChanged` filtering (lines 78-88, 713), file routing (377-383)
   and Down-to-grid (716-718). `/` shortcut focuses it; Esc blurs before
   quitting.
6. **New shelf region (insert between search/chips row and the grid,
   around lines 802-804).** `ShelfRow.qml`: horizontal `ListView` of wide
   `FocusCard`s ("Sugeridas"), model = pinned/suggested app ids
   (Calculadora, Notas, Reloj, Archivos, Ajustes, Fotos by default).
   Hidden while searching (query non-empty) so results own the screen.
7. **App grid (lines 804-896).** `cellWidth` 136 → 180, `cellHeight`
   134 → 174 (window metrics); delegate replaced by `FocusCard.qml`
   (tile 164x158 radius 20, icon well 64, label emphasis on focus).
   Keep `currentIndex` sync, empty-state text (890-895) and Enter-launch
   (886-887). File results list (898-1007) stays below the grid unchanged.
8. **Quick panel (lines 1011ff) and IA/about pages.** Untouched except
   adopting `FocusCard` metrics for their cards in a follow-up; out of
   scope for the first integration.
9. **New components to add beside `main.qml`:**
   - `FocusCard.qml`: props `focused`, `pressed`, `accent`, `tier`,
     `reduceMotion`, `variant` (`grid|wide`); renders glyph well, label
     (and description for wide), ring, press dip, and — only when focused
     and tier ≥ Balanced — the shadow/glow layer. Basic tier must not
     instantiate any layer/shader item.
   - `ShelfRow.qml`: horizontal list, parallax `contentX` offset clamped
     ±12 px, focus road glue with the grid.
   - `AmbientGlow.qml`: single radial-glow item (shader or blurred
     rectangle), visible only on High (faint static on Balanced, absent
     on Basic), position/colour bound to the focused card.
   - `TopBar.qml`: §9.3 contents.
10. **Focus road.** Root-level `Keys` handler (or `FocusScope`) owning
    `moveFocus(dx,dy)` across TopBar → ShelfRow → GridView rows; mouse
    hover sets the same current index (both lists) so pointer and keys
    never disagree. Esc sequence: blur search → exit Modo TV → quit.

Rollback: the incumbent layout is one file; integration replaces regions
in that file plus three new component files. Reverting is a file restore.

## 10. Tier degradation plan (§2.1 budgets)

Budgets from the spec: Basic = 2 GB RAM minimum, no blur or animated
transparency, reduced shell animations, static background; Balanced = 4-8 GB,
light blur, standard animation; High = 8 GB+ dedicated GPU, full effects.
Always: 60 fps cap in the shell, idle under 300 MB, nothing heavy resident.

| Effect | Basic | Balanced | High |
|---|---|---|---|
| Focus scale | 1.02 | 1.06 | 1.06 |
| Focus ring + label bold | Yes | Yes | Yes |
| Card shadow | None (no layer items created) | Soft shadow on focused card only | Shadow + accent glow on focused card |
| Ambient glow quad | Absent | Static, opacity 0.18, no travel animation | Animated travel 300 ms + colour follow |
| Shelf parallax | Off | ±12 px | ±12 px |
| Background | Static deep gradient | Static gradient | Gradient + glow (still one quad) |
| Motion durations | 0-120 ms, ring only | §5 values | §5 values |
| Blur (`layer`/shader) | None anywhere | Focused card only | Focused card + glow quad |

Cost rule for the implementer: at most **one** shadow/glow layer exists at
any moment (the focused card's), never 18. The glow is a single full-window
quad, cheap even on llvmpipe, and is the first thing cut if a frame budget
misses. Tier detection follows the spec (RAM + GPU at boot, user override in
Ajustes → Apariencia → Rendimiento); the HTML `?tier=` param and buttons are
the prototype mirror of that override.

## 11. Open questions for the caller

1. **Modo TV entry point:** top-bar button only, or also an automatic
   suggestion when the Shell opens on a fullscreen display? (Proposal:
   button only, persisted.)
2. **Shelf membership:** are the six suggested apps the right default set,
   and should the shelf follow recency (recently opened) instead of a fixed
   pin list once usage data exists?
3. **Glow colour source:** per-app accent from the app model (prototype
   assumption) or always the SofIA gradient midpoint? Per-app is livelier
   but needs an accent field in `apps.json`.
4. **Basic-tier shelf:** keep saturated gradient fills (flat, no effects) or
   flatten to card token with accent glyph chips? Prototype keeps flat
   gradients; either is defensible, costs differ.
5. **Grid metrics at 920 px:** 164 px tiles give ~5 columns and scrolling;
   confirm that trade against the incumbent ~6-column density is wanted in
   the windowed default, or prefer 148 px tiles in windowed mode and 164+
   only in Modo TV.

## 12. Deliverable index

In `E:\genesis\design\sofia-shell-tvos\`: `DESIGN.md` (this file),
`prototype-shell.html`, `prototype-desktop.png`, `prototype-shelf.png`,
`prototype-basic.png`, `capture.py`, `prototype-desktop-small.png`,
`prototype-shelf-small.png`, `prototype-basic-small.png`. Zero writes were
made outside this folder; `E:\genesis\build\config` was read only.
