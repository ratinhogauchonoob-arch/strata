# Strata Engine

Strata Engine is Strata's own PS5 engine: a **fork of KytyPS5** (GPL-2.0), in `strata-engine/`.
We add the system functions games need one at a time, using the other engines as a reference.
Strata runs it in KytyPS5's place.

## How it gets to players

- Every push builds it in the cloud, **only when `engine/strata-engine` changed**: its release is
  named after the code (`engine-<tree>`), so the same code is never built twice.
- The Strata build puts it **inside Strata** (`engine\strata\…`), together with PS5PCEM, SharpEmu and
  AnyPS5 (`engines\…`, see `tools/fetch-engines.ps1`). Strata works without internet.
- With internet, Strata gets newer engines by itself when it starts (Settings → Engines →
  "Update engines automatically"). Saves (`_SaveData`, …) move along with KytyPS5/Strata Engine.

## Folders

```
engine/strata-engine/      Strata Engine (C++). Its 3rdparty/ libraries are links to their own repos.
tools/motors-logs.py       games × engines table + where to find missing functions → report.html
tools/fetch-engines.ps1    puts every engine inside Strata (cloud build; works on a PC too)
logs-games-motors/         testers' diagnostics (stay on the PC, not in git)
..\ref\                    PS5PCEM (Zig), SharpEmu (C#), AnyPS5 (C++): read only, not in git
```

## From a crash to a working game

1. Put testers' `diagnostics-*.txt` (the **Report a bug** button) in `logs-games-motors/`.
2. `python tools/motors-logs.py` shows, per game, which engine runs it and every function Strata
   Engine is missing, with the file and line where another engine has it.
3. Write the function in C++ in `engine/strata-engine/src/libs/`, registered like KytyPS5 does:
   `LIB_FUNC("nid", Namespace::Function);`.
4. Commit and build (`compilar_na_nuvem.bat`): the engine is rebuilt and goes inside the test build.

## Licenses

| Source | License | What we may do |
|---|---|---|
| KytyPS5 (our base) | GPL-2.0 | Change anything |
| AnyPS5 | GPL-2.0 | Copy and adapt code |
| SharpEmu | GPL-2.0 | Port code from C# to C++ |
| PS5PCEM | GPL-3.0 | **Read only**: understand a function, then write our own. Never copy its code. |

Strata Engine stays GPL-2.0. It goes inside public Strata builds too, so its code is public with
Strata (this folder). Keep each file's copyright lines, and say where code came from in the commit
message (`Port sceXxx from SharpEmu`).
