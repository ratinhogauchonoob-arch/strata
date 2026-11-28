# logs-games-motors

Drop here what testers send you:

- **Diagnostics files** (`diagnostics-*.txt`) from the **Report a bug** button in Strata test builds
  (or Developer → Export diagnostics). They contain what every engine did with every game.
- **Compat files** (`<TITLE_ID>.json`) copied from a Strata `data/compat` folder.

Then run `python tools/motors-logs.py` in the Strata folder. Sub-folders are fine (one per tester).

Files in here stay on this PC (not in git): they include testers' PC specs (GPU, CPU, RAM, Windows).
