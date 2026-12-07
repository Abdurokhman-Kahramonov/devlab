# Plan: "Terminal first" redesign

Status: **done** (2026-12-07, steps 1–5). The owner wrote the spec below and answered the open
questions. It replaces the "calm and clean" look from `ui-refresh.md`. One PR per step; after each
step the owner checks it in the browser before the next one starts.

## Decisions (owner, 2026-12-07)
- **Fonts are self-hosted**, not loaded from Google Fonts. The CSP only allows `font-src 'self'`,
  and devlab is a local, offline app that should not call Google. Geist v1.9.2 (SIL OFL 1.1) is
  vendored in `static/vendor/fonts/` with its licence, listed in `VERSIONS.md`.
- **Colour themes, light and dark** (owner, later the same day; this replaced "dark only").
  Four palettes on the one layout: Plum (the spec's colours, plus a light version), Forest, Ocean
  and Mono. Settings has "Colour theme" (with swatches) and "Light or dark" (Same as my computer /
  Light / Dark), saved in `config.yaml` as `theme` and `mode`; `<html>` carries `data-theme` and
  `data-mode`. Colour tokens are `light-dark(light, dark)` pairs that follow `color-scheme`, so
  each token is written once per theme. **The terminal stays dark in both modes** (terminal
  tokens are plain hex, and the terminal area sets `color-scheme: dark`); xterm reads its colours
  from the theme. `ThemeContrastTest` checks every text colour of every theme, both modes, for
  4.5:1. Needs `light-dark()` (Chrome/Edge 123+, Firefox 120+, Safari 17.5+).
  Alternative whole layouts were offered and declined: every page would exist twice.
- **Settings save on click** (owner asked, 2026-12-07): no Save step; saves run one at a time
  in the background, theme and light/dark apply at once, a language change reloads the page (a
  note says so). The Save button remains for browsers without JavaScript.
- **Two-VM labs (1.8, 1.9):** a small segmented control "lab1 | lab2" sits in the top bar's
  machine status and picks the terminal; the IP shown is the selected VM's. Lab `links` show next
  to it as text links while their VM runs. One-VM labs look exactly as in the spec.
- **Course hero state is filled in after load.** The server renders the lab and module. app.js
  adds the lesson part from the browser's saved tutorial progress. An HTMX request adds the machine
  sentence when Multipass answers, so the page never waits on it. The button text follows.
- **"Most recent in-progress lab"** uses `LabProgress.startedAt` (latest wins). Done labs get the
  `--ok` dot (`LabStatus.COMPLETED`).
- **Start is renamed "Start machine"** ("Start machines" for two VMs). It creates or boots the
  lab's VMs and, the first time, runs the lab setup; it does not start a timer.
- **Hero text when the VM is off:** "{vm} isn't running; you start it from the lab." instead of
  the spec's "{vm} will start when you open the lab": opening a lab does not boot its VMs, Start
  machine does.
- **`p` shortcut** on the course page opens the hero lab (ignored while typing in a field).
- ~~The drag divider from `ui-refresh.md` step 2 is removed~~ **Changed after step 5 (owner):** a
  resize handle sits in the 12px gap between terminal and lesson panel. Drag, or focus it and use
  ←/→ (Shift for bigger steps), Home/End for the smallest/largest, Enter or double-click to reset. The panel stays between 320px
  and 60% of the row; the width is remembered for all labs (localStorage). Hidden under 1000px,
  where the lesson sits below the terminal.
- **xterm details** (step 4): ligatures are off in the terminal (xterm measures a character by
  repeating it, and Geist Mono's ligatures made it pad dots apart); xterm.css paints its viewport
  black, so app.css sets it to `--bg-terminal`; theme colours are passed to xterm as hex. ANSI blue
  and cyan have no token and use fixed soft tones.
- **Colours not in the spec:** `--warn` and `--bad` are still needed (Setup checks, failed
  Check results). Picked to fit the palette and pass 4.5:1 on every background.

## Steps (PRs)
1. Tokens and fonts, plus colour themes and light/dark (#19, merged). Until steps 2-5 rewrite each page, the old token names stay as
   aliases of the new ones, so every page keeps working in the new colours.
2. App header (#20, merged).
3. Course page (#22).
4. Lab view (#23).
5. Other pages (VMs, Setup, Settings): tokens and header only; drop the leftover aliases, pill
   chips and arrows (this PR). Buttons follow spec 3 everywhere (secondary by default, one
   primary); notes and cards lose their tinted backgrounds; the VM state is a status dot with
   text; `ThemeContrastTest` fails if an old token name comes back. Exception: a tutorial's
   **Run** buttons stay small primaries inside their dark command block (one per command), as
   the command is the action of that step.

Each step: `./mvnw verify`, screenshots at 1440px and 900px (and phone width for 3 and 4),
code-reviewer; security-reviewer too when JS or server code changes (steps 3 and 4).

## Spec (as given by the owner)

# devlab UI redesign: "Terminal first"

This spec is for Claude Code. It describes the new look for the devlab web UI. Restyle the
**existing** frontend to match it. Don't change any behaviour, API calls or routes unless this file
says so.

### 1. The idea in one line
Calm, dark plum, very little chrome. The terminal is the hero. The course page is basically "your
next lab" plus a plain list. In the lab view the terminal takes most of the screen and the lesson
sits in a side panel on the right.

Don't bring back: navy background with one bright blue accent; rounded cards with pill badges
everywhere; ALL-CAPS labels like "CONTINUE WHERE YOU LEFT OFF"; "→" arrows in button text; meta
strings joined with middle dots (write "Easy, 15 min"); the `>_` logo tile (the logo is the word
"devlab"); emoji and gradient backgrounds.

### 2. Design tokens
```css
:root {
  --bg-page:        #241726; /* course page background, header in lab view */
  --bg-terminal:    #1A101C; /* lab view background and terminal area */
  --surface:        #2F2032; /* lesson side panel */
  --surface-active: #31213A; /* highlighted (current) row in lists */
  --surface-sunken: #241726; /* segmented control track */
  --border:         #4A3550; /* panel dividers, secondary button borders, active segment */
  --text:           #F3E9EE; /* main text */
  --text-muted:     #C2AEBB; /* meta text, secondary labels, inactive nav */
  --text-faint:     #8C7690; /* ONLY decorative: "/" separators, hollow status dots. Never body text. */
  --terminal-text:  #E9DDE4;
  --accent:         #FF8FB1; /* primary button bg, command names, "in progress" dot, ~ in prompt */
  --on-accent:      #241726; /* text on --accent */
  --ok:             #8FE3B0; /* "machine running" dot, user@host in prompt */
  --font-sans: 'Geist', 'Segoe UI', system-ui, sans-serif;
  --font-mono: 'Geist Mono', Menlo, Consolas, monospace;
  --radius-sm: 8px;   /* segmented control items */
  --radius-md: 10px;  /* buttons, list rows */
  --radius-lg: 12px;  /* big primary button on course page */
  --radius-xl: 16px;  /* lesson side panel */
}
```
Weights: Geist 400 / 500 / 600, Geist Mono 400 / 500.

| Use | Font | Size / line-height | Weight | Extra |
|---|---|---|---|---|
| Course page hero title | sans | 54px / 1.05 | 600 | letter-spacing -0.035em, `text-wrap: balance` |
| Lesson step title (panel) | sans | 30px / 1.1 | 600 | letter-spacing -0.03em |
| Body | sans | 16–17px / 1.55 | 400 | |
| Hero paragraph | sans | 19px / 1.55 | 400 | `--text-muted`, max-width 32em |
| Section heading ("Foundation") | sans | 17px | 600 | |
| Meta / small | sans | 14–15px | 400 | `--text-muted` |
| Lab numbers, IPs, commands | mono | 13–15px | 400 | |
| Terminal | mono | 15px / 1.65 | 400 | |

Everything is sentence case. No uppercase transforms and no letter-spaced labels.

### 3. Shared components
**Buttons:** real `<button>` (or `<a>` when navigating), min height 40px (44px+ for main actions).
- Primary: bg `--accent`, text `--on-accent`, 600, `--radius-md` (`--radius-lg` on the course hero),
  no border. One per screen area.
- Secondary: transparent, 1px `--border` border, text `--text`, `--radius-md`.
- Light (lesson panel "Go to practice"): bg `--text`, text `--on-accent`, 600.
- Text link: `--text`, underline, `text-underline-offset: 4px`.
- Focus: `outline: 2px solid var(--accent); outline-offset: 2px;` on every interactive element.

**Status dot** (8–10px, `aria-hidden`, status also as text): in progress = filled `--accent`;
not started = hollow `1.5px solid var(--text-faint)`; done = filled `--ok`; machine running =
filled `--ok`.

**Segmented control** (Learn / Practice): track `--surface-sunken`, padding 3px, `--radius-md`,
gap 4px. Item min-height 36px, padding 0 14px, `--radius-sm`, 15px. Active: bg `--border`, text
`--text`, 500, `aria-selected`/`aria-pressed`. Inactive: transparent, `--text-muted`.

### 4. Course page
Background `--bg-page`. One centered column, max-width 760px, padding `88px 32px 96px`, 80px
between hero and list.

**Header:** 64px, padding 0 32px, no border, page bg. Left "devlab" link (18px, 600,
letter-spacing -0.01em). Right nav links 15px, min-height 44px, padding 0 12px; active `--text`
500 `aria-current="page"`, inactive `--text-muted`. Wraps on small screens.

**Hero:** the lab to continue (most recent in progress, else first not started). h1 = lab title
only. Paragraph from real state, e.g. "Lab 1.1 in Foundation. You've read the lesson, so practice
is next. {vm} is up and waiting." / "Lab 1.1 in Foundation. You're on step {n} of {total} of the
lesson." / VM not running: "{vm} will start when you open the lab." Primary button text follows
state ("Open lab1 and practice", "Continue the lesson") and links to the lab view; it holds a
`<kbd>P</kbd>` hint (mono 13px, 1px `--on-accent` border, radius 6px) for the `p` shortcut.
"Review lesson" text link opens the lab on the Learn tab.

**Lab list:** header row = track name (h2 17px 600) left, "{done} of {total} done" muted 15px
right. `<ol>`, each row an `<a>`: `grid-template-columns: 20px 44px minmax(0,1fr) auto; gap: 12px;
align-items: center; min-height: 56px; padding: 0 16px; margin: 0 -16px; border-radius:
var(--radius-md)`. Columns: status dot, lab number (mono 15px muted), title (500), "Easy, 15 min"
(muted 15px; drops under the title or hides on phones). Current row bg `--surface-active`, others
on hover. No row borders. More than 5 labs: show 5 and a "{n} more labs" button that expands.
Repeat per track.

### 5. Lab view
Full viewport height, bg `--bg-terminal`.

**Top bar** (replaces header and bottom action bar): bg `--bg-page`, min-height 56px, padding
`8px 16px 8px 24px`, wraps. Left breadcrumb: "devlab" (link, 17px/600) / "Foundation" (link, muted
15px) / h1 "1.1 Find your way around the shell" (15px, 500); "/" in `--text-faint`. Right: machine
status (dot + "lab1 10.97.0.248" mono 13px muted, real state: "stopped", "starting…"), then
Reset (secondary), Check (secondary), Start (primary), same handlers as before.

**Terminal area:** `flex: 999 1 560px; min-width: 0`, fills the height. Existing xterm, restyled:
background `--bg-terminal`, foreground `--terminal-text`, mono 15px / 1.65, padding 28px 32px.
xterm theme: background #1A101C, foreground #E9DDE4, cursor #E9DDE4, green #8FE3B0,
magenta/brightMagenta #FF8FB1, other ANSI colours matched to the plum palette. No tab strip.

**Lesson side panel:** `<aside aria-label="Lesson">`, `flex: 1 1 420px`, margin 12px, bg
`--surface`, `--radius-xl`, overflow hidden, column.
- Header (padding 14px 20px, bottom border): Learn/Practice segmented control left, "Step n of
  total" muted 14px right.
- Body (scrolls, padding 22px 22px 16px, gap 10px): step title h2 30px/600; paragraphs `--text`,
  secondary lines `--text-muted`; inline code and command names mono 14px `--accent` without chip
  background; the "Command / What it does" table becomes a definition list (`dt` mono 14px
  `--accent`, `dd` 15px `--text`, 14px between items); code blocks bg `--bg-terminal`,
  `--radius-md`, padding 12px 14px, mono 14px.
- Footer (padding 14px 20px, top border): Back (secondary) left, Go to practice / Next (light)
  right.
- Reading time dropped, unless it fits in the panel header as muted text.

**Responsive:** under ~1000px the terminal goes on top (min-height 420px) and the panel below at
full width; the top bar wraps with actions on their own row on phones; hero h1 ~40px below 600px.

### 6. Accessibility
`--text` and `--text-muted` pass 4.5:1 everywhere (checked: lowest is muted on the active
segment, 5.3:1); `--text-faint` is decoration only. Real elements, visible focus ring, dots
`aria-hidden` with status as text, respect `prefers-reduced-motion`, no entrance animations.
