# Contributing to Strata

Thanks for helping! Strata is in beta, so the priority is **fixing bugs before adding features**.
New here? Look for issues labelled **[good first issue](../../labels/good%20first%20issue)** — each one says which files to touch.

## Ground rules
- No games, firmware, BIOS files, keys or links to them — in code, issues or pull requests.
- Source text in the UI is US English and never uses console brand names or logos. Spanish and Portuguese come from `ui/js/i18n.js`; German, French, Italian and Russian from `ui/js/lang/*.js`.
- Keep the GPL notices and the engine credits (KytyPS5, PS5PCEM, SharpEmu, AnyPS5).

## Quick start (no game or console needed)
1. **Interface only:** serve the `ui/` folder (`python -m http.server 8765` inside `ui/`) and open `http://localhost:8765/index.html`. `ui/js/api.js` fakes the whole backend with demo games, so every screen works in a normal browser. Add `?lang=es` or `?lang=pt` to see the translations.
2. **Backend:** install Rust, then `cd src-tauri && cargo test --lib`. The tests run on Linux, macOS and Windows.
3. **The full app:** `npx @tauri-apps/cli@^2 dev` from the repository root (Windows is the main target).

## Where things are
| Folder / file | What it does |
|---|---|
| `src-tauri/src/engines.rs` | The engine list, the command line each engine gets, the order Strata tries them in |
| `src-tauri/src/engine.rs` | Starting and watching an engine, logs, exit codes in words |
| `src-tauri/src/compat.rs` | Reads `eboot.bin`, reads why an engine stopped, scores engines per game |
| `src-tauri/src/download.rs` | Downloads engines from their own GitHub releases |
| `src-tauri/src/settings.rs` | `settings.json`, defaults and migrations |
| `ui/js/app.js` · `schema.js` | Screens and the settings list |
| `ui/js/i18n.js` | Translations: one row `[English, Español, Português]` per text |
| `ui/js/lang/*.js` | German, French, Italian, Russian: arrays in the same order as `i18n.js` (`node tests/i18n_check.mjs` checks them) |
| `CLAUDE.md` | Short technical notes per version — read this before a big change |

## Common changes
- **Translate or fix a text:** find the English text in `ui/js/i18n.js` and edit the Spanish or Portuguese column. A new text in the UI needs a new row, plus an entry at the same position in each `ui/js/lang/*.js`. For German, French, Italian or Russian, edit the same position in `ui/js/lang/xx.js`. **A new language:** copy `ui/js/lang/de.js`, translate it, import it in `i18n.js`, and add its code to `settings.rs` and the Language list in `schema.js`.
- **Add an engine:** an entry in `ENGINES` and a match arm in `plan()` (`engines.rs`), its download in `download.rs`, its fatal messages in `compat::scan_line`, and tests next to the existing ones.
- **A new setting:** the field in `settings.rs` (with a default), the row in `ui/js/schema.js`, and the texts in `i18n.js`.

## Before you open a pull request
- `cargo test --lib` passes, and `cargo clippy` adds no new warnings.
- For UI changes: `python tests/ui_smoke.py` (needs Playwright and Chromium) — it opens every screen in four window sizes and in Spanish.
- One topic per pull request, with a screenshot for anything you can see.
- Add a line to `CHANGELOG.md` under the version being prepared.

## Testing games instead of code
That helps just as much: open a **[Game test](../../issues/new?template=game_test.yml)** with the game, engine, FPS and your PC.

## Reporting bugs
Use the website form (https://strata.gbxstudios.com/report) or the GitHub issue template, with the diagnostics file from *Developer → Export diagnostics*.
