# Plan: Learn before you practice (interactive tutorials)

Status: **done** (2026-12-07): step 1 in #14, step 2 (labs 1.2–1.9; lint requires the file) in
the next PR. Asked for by the owner: "first tutorial and then practice lab … interactive and simple, everything explained in simple words". Decision D18.

## Goal
Done when: every Module 1 lab opens on a short **Learn** step that teaches, in plain words, every
command the task needs (with Run buttons and quick questions), and then the **Practice** step (the
task, hints, Check) as today. A beginner who has never used Linux can do the task after reading.

## Format (project.md 6.7)
`TUTORIAL.md` next to `README.md` (`TUTORIAL.uz.md` optional). Plain Markdown plus two block types:
- Every `## ` heading starts a new **step** (one card on screen). Text before the first `## ` is
  the intro on the first card.
- ` ```run ` block: one command. Shown with a **Run** button that types it into the lab terminal
  and presses Enter.
- ` ```quiz ` block: a question, then options `- [x]` (right) / `- [ ]` (wrong), then an optional
  `> why` line shown after a right answer.

`devlab lint` checks: run blocks hold exactly one non-empty line; quizzes have a question, 2–5
options and exactly one right option; at least one step. PR 1 keeps the file optional; PR 2 makes it
required once every Module 1 lab has one.

## Lesson page
- Left pane gets two tabs: **1 · Learn** and **2 · Practice**. A lab without a tutorial shows only
  Practice, as today.
- A lab the learner hasn't started opens on Learn; a started or completed lab opens on Practice.
- Learn shows one step at a time: "Step 2 of 7", Back / Next; the last step's button goes to
  Practice. The step is remembered per lab in `localStorage` (nothing on the server).
- Run buttons work when the terminal is connected; before Start they show "Click Start first".
- Quiz: click an option → ✓ with the "why", or "Not quite, try again". Plain JS in `app.js`, no
  new library (Alpine isn't vendored yet and this needs ~100 lines).
- The Learn tab shows the reading time (words / 150, rounded up).

## Steps (PRs)
1. Format parser + lint (core), renderer + lesson page + JS + CSS (app), uz strings, tests,
   tutorial for lab 1.1, project.md (D18, 6.7, 9.1).
2. Tutorials for labs 1.2–1.9; lint makes `TUTORIAL.md` required.

## Files
- core: `labs/Tutorial.java` (parse steps / run / quiz, shared by lint and the app),
  `LabValidator`, `LabDetail` (+ tutorial Markdown), `DefaultLabEngine`.
- app: `web/TutorialRenderer.java`, `LabController`, `lesson.html`, `app.js`, `app.css`,
  `messages*.properties`.
- labs: `01-foundation/*/TUTORIAL.md`.

## How the content was checked
Every `run` command of every tutorial was run on a real lab VM as `learner` (a script extracts the
blocks and reports exit codes), except `top`, which needs a screen. The two-machine steps of
1.8/1.9 (`lab2`, the inventory service) only work once that lab has started. The examples use
other folders, a practice user and practice services, so Run never solves the lab itself.

## Not now
- `devlab learn <id>` in the CLI (the tutorial is interactive; the terminal version can come later).
- Uzbek tutorials (English first, like the READMEs).
