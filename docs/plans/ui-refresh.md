# Plan: UI refresh (more appealing, easier to read and follow)

Status: **done** (2026-12-07; the owner chose the "calm and clean" style), then **replaced** by
`terminal-first.md` (the owner's "Terminal first" spec). Asked for by the owner: "make the UI better, like more appealing and easy to read/follow".

## Goal
Done when:
- every screen has one obvious next action;
- lesson text is comfortable to read (line length, size, spacing);
- the learner always sees where they are (which lab, which step, is the machine running);
- light and dark mode both look finished.

Same stack: plain CSS, Thymeleaf, a little plain JS. No new library, no web fonts, no build step.
All ids and `data-*` hooks used by app.js and the tests stay.

## What changes

### 1. Look and feel (all pages)
- **Colours:** a calmer palette with one accent colour, and coloured difficulty chips (easy green,
  medium amber, boss red).
- **Shape:** cards with soft borders and shadows, 10px corners.
- **Spacing:** more room between sections; titles get a lead line underneath.
- **Reading text** (lesson page, step 2): 17px with 1.65 line height, lines capped at about 70
  characters.
- **Top bar:** a small logo mark and nav items as pills. (A "machine running" dot was dropped: it
  would ask Multipass on every page load, which takes seconds.)

### 2. Course map
- **"Continue" card at the top:** shows the lab you're on (or the next one to do), with a big
  **Continue →** button.
- **Module header:** "2 of 9 done" plus a progress bar.
- **Labs as a path:** a numbered circle per lab, joined by a line.
  - done: green ✓
  - in progress: amber
  - next up (the lab the top card points to): its row is highlighted in the accent colour; its
    circle is accent too, or stays amber if that lab is already in progress
  - Each row shows the title, chips and minutes. The whole row is clickable.

### 3. Lesson page
- **Header** above the tabs: "← Course", then "1.2 The disk is full", then chips (difficulty,
  minutes, status). The title is visible on Learn too.
- **"Recommended first":** a quiet one-line tip that links to that lab, instead of a warning box.
- **Learn / Practice:** a two-step stepper, ① Learn → ② Practice. Learn gets a ✓ once its last step
  has been reached.
- **Steps:** clickable step dots (they replace the progress bar), so you can jump back.
- **More room to read:** the panes split about 45/55 instead of 40/60. A divider you can drag
  changes the split, and it is remembered.
- **Run blocks:** look like a mini terminal (dark, `$` prompt) with a **▶ Run** button inside.
- **Quizzes:** a "Quick check" card with A/B/C option badges. Blockquotes become tip boxes.
- **Terminal before Start:** a friendly card that says "Your lab machine is off. Press **Start**
  (about a minute)", instead of an empty black area.
- **Action bar:**
  - a status pill on the left (● Running / ○ Stopped / Starting…);
  - the button that matters is the primary one (Start while stopped, Check while running);
  - a short line of help: "Done? Press Check to grade your work."

### 4. Setup, VMs, Settings
Same cards and chips. Setup checks become rows with a coloured status badge and the fix underneath.

## Steps (PRs)
1. (#16, merged) Look and feel, plus the course map (CSS tokens, `layout.html`, `map.html`, controller data for
   "Continue" and "x of y done", new message keys en/uz, tests).
2. (#17, merged) Lesson page (`lesson.html`, `app.js` for the stepper, dots, divider and action-bar state, CSS,
   tests).
3. (this PR) Setup, VMs and Settings pages (templates, CSS, translated VM states, tests).

Each PR gets the same checks:
- screenshots in light and dark mode, at 1440px and 900px wide;
- `./mvnw verify`;
- code-reviewer; security-reviewer too if the JS changes (step 2).

## Not now
- A per-lab one-line summary on the map: it needs a new `lab.yaml` field, which is a format change.
- Custom web fonts: the system font stays (no downloads, works offline).
