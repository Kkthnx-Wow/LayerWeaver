<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# Testing

## Fast suite

The repository ships a dependency-free runner and a WoW API mock so pure logic
can be tested without a client:

```bash
lua5.1 Tests/run.lua Tests/spec/*_spec.lua
TOC=11509 lua5.1 Tests/run.lua Tests/spec/*_spec.lua
TOC=16001 lua5.1 Tests/run.lua Tests/spec/*_spec.lua
TOC=20506 lua5.1 Tests/run.lua Tests/spec/*_spec.lua
```

`TOC` selects the client profile used by `Tests/wow_mock.lua`. The same spec
files run under real busted and the fallback runner. The fallback runner
supports `describe`, `it`, `before_each`, `after_each` and the assertions in
`Tests/run.lua`, so a spec must stay inside that set.

## Busted

Busted 2.3.0 is installed locally for this addon at
`.tools/lua/bin/busted.bat`, with its rocks in `.tools/lua`. It was built by
`Tools/setup-busted.sh`, which creates a small Lua 5.1 development prefix
(headers and import library) under `.tools/lua51` so LuaRocks can compile
`luasystem`, `lua-term` and `luafilesystem` with MSVC. `.busted` discovers
`Tests/spec/*_spec.lua`:

`Tools/busted-rocks.txt` pins the whole toolchain, so a rebuild resolves the
same versions instead of the newest matching ones: busted 2.3.0-1 with
luassert 1.9.0-1, say 1.4.1-3, lua-term 0.8-1, lua_cliargs 3.0.2-1, luasystem
0.7.1-1, dkjson 2.11-1, mediator_lua 1.1.2-0, penlight 1.15.0-1 and
luafilesystem 1.9.0-1. Setup installs the list top to bottom, leaf packages
first, so every line adds exactly the version it names. An existing tree is
reused only when every pinned version matches, and one that drifted (a missing
rock, a newer version or a leftover older one) is rebuilt from the list. The
launcher validates the pin list and the `TOC` client through
`Tools/shared.sh` and, for a local install, verifies the same set before
running, so `Tools/check.sh` fails on a broken pin file or a drifted tree
instead of staying green.

```bash
Tools/busted.sh Tests/spec
Tools/busted.sh
```

The launcher uses the local install, refuses a stale wrapper, and falls back to
a system `busted` if no local install exists. The raw wrapper remains available:
`cmd //c ".tools\\lua\\bin\\busted.bat" Tests/spec`.

`Tests/wow_mock.lua` reads `TOC`, so the same suite also runs for the other
clients: `TOC=16001 Tools/busted.sh Tests/spec` (Forever) and
`TOC=20506 Tools/busted.sh Tests/spec` (TBC Anniversary). `Tools/busted.sh`
accepts only the clients listed in `LayerWeaver.toc`, and rejects any other
`TOC` value instead of running the wrong profile; `--version` is exempt
because it only reports the installed version. `Tools/check.sh` runs each of
those clients with busted.

Verified on this machine: every spec passes for each client in
`LayerWeaver.toc`. `Tools/check.sh` runs the suite automatically when the
local wrapper is present, and also accepts a system `busted` on `PATH`. If
neither is found, the check fails instead of silently passing on the fallback
runner.

The install is local to this checkout and `.tools/` is ignored. If it is
removed or stale, rerun `Tools/setup-busted.sh`. It needs Git Bash, a Windows
Lua 5.1 install with `lua5.1.exe` and `lua51.dll` (the Chocolatey package has
both), the Visual Studio 2022 C++ x64 workload, `curl`, `tar`, `unzip`,
`sha256sum` and network access. On a normal Unix Lua 5.1 installation with
development headers, use `luarocks install busted` instead.

The setup script also runs the spec suite when an install already exists. It
runs the suite on the default client, so a stray `TOC` does not affect setup.
A failing suite makes setup exit nonzero without deleting or reinstalling the
toolchain, so a test failure is reported separately from an install problem.
Change `Tools/busted-rocks.txt` deliberately when upgrading busted or one of
its dependencies; a rebuild then installs the new pins.

## LayerAnarchy interop harness

`Tests/anarchy_harness.lua` loads the real `Core/` files against an expanded WoW
mock and checks the LayerAnarchy channel names and wire replies:

```bash
TOC=11509 lua5.1 Tests/anarchy_harness.lua
TOC=16001 lua5.1 Tests/anarchy_harness.lua
```

It includes a host guild `HI` regression: a host with the interop setting on
must send the guild announcement, which is the behavior the `active` scope bug
had broken. `Tools/check.sh` runs the harness for the Classic-family clients
the TOC declares.

## What the mock covers

`Tests/wow_mock.lua` loads `Locales/Locale.lua`, `Core/Util.lua` and
`Core/Settings.lua` against a fake addon namespace. It provides the APIs those
files read, plus a `strsplit` that keeps empty fields like the game's: `GetBuildInfo` with the TOC profile,
realm and unit name helpers, a settable `issecretvalue`, the clock and
calendar, `Enum`, `C_Map`, `C_Timer`, loot selection and faction data. It also
exposes `NS.setPlayerName` and `NS.setSecret` so cache invalidation and secret
filtering can be tested.

The mock is intentionally narrow; add a fake only when a spec exercises that
path. `Tests/spec/slash_spec.lua` adds a fake `SlashCmdList` plus stubs for
`NS.layerList`, `NS.requestSwap`, `NS.requestSwapGuild` and
`NS.layerIsPrivate` (functions `Core/Layer.lua` and `Core/Request.lua` own),
loads `UI/Slash.lua`, and checks the `/lw log` output, the help lines, the
unknown-command reply, the `/lw swap` replies, the `/lw guild` reply, the
list commands, the option toggles, `/lw delay` and `/lw stats`.

Other specs load more modules on top of the mock with their own stubs.
`host_spec` loads `Core/Send.lua` and `Core/Host.lua`, since Host matches
refusal lines with Send's shared patterns. `layer_spec` loads `Core/Layer.lua`,
`send_spec` loads `Core/Send.lua`,
`request_spec` and `request_who_spec` load `Locales/Locale.lua` and
`Core/Request.lua`, `guests_spec` loads `Core/ChatFilter.lua` and
`Core/Host.lua`, `autoleave_spec` loads `Core/Request.lua` and `Core/Who.lua`,
and `askmatch_spec` and `cap_spec` load the module they are named after.

The window specs share `Tests/fake_ui.lua`, fake frames that remember their
template, scripts, text and shown state and count every setter call.
`widgets_spec` loads `UI/Widgets.lua`, `panel_spec` loads `UI/Options.lua` and
`UI/Panel.lua`, `minibar_spec` loads `UI/MiniBar.lua` and `menu_spec` loads
`UI/Menu.lua`. They prove states, clicks and saved settings, never looks.

`notices_spec` loads `UI/Theme.lua` and `UI/Notices.lua` on a child table so
its stubs stay out of the shared mock, `settings_spec` checks the saved list,
flag, delay and lifetime repair, `locale_spec` checks every translation
against the English keys, and `theme_spec` loads `UI/Theme.lua`. The interop harness described above has its own larger stub
layer because it loads several Core modules.

## In-game checks

`Tools/check.sh` reads the clients from `LayerWeaver.toc` and runs the local
busted suite and the fallback suite for each of them, then the interop harness
for the Classic-family clients it declares. It fails if busted is missing,
stale, or reports no successful tests. The fallback runner remains available
for running the spec files directly if the ignored `.tools` tree is absent.

`Tests/run.lua` cannot prove frame behavior, taint safety, event payloads or
SavedVariables loading. After a change that touches frames, events, combat,
SavedVariables or another addon, test it in the game.

1. `/reload`, then exercise the affected path.
2. Toggle the feature off and on.
3. Enter and leave combat.
4. Change zones.
5. `/reload` again and check that nothing doubled up.

Run the interop harness after changing `Core/Anarchy.lua` or the ask path:
`TOC=11509 lua5.1 Tests/anarchy_harness.lua`, and `TOC=16001` for Forever.

`Docs/IN-GAME-CHECKS.md` lists the open live checks for recent changes, with
the `/dump` lines that settle them. Add to it when a change needs the client.

## Pre-push hook

`Tests/hooks/pre-push` runs before every push once enabled with
`git config core.hooksPath Tests/hooks`. It runs `Tools/check.sh` when lua5.1,
luac5.1 and luacheck are on PATH. Otherwise it parses every file with LuaJIT,
flags `goto` and labels, and runs the specs for each TOC client plus the
interop harness. Skip it in an emergency with `git push --no-verify`.

## Releasing

1. Move the `## Unreleased` notes in `CHANGELOG.md` under a heading for the
   new version, and set the same `## Version` in `LayerWeaver.toc`.
2. Test in the game.
3. Push a tag named after the version, for example `git tag -a 1.0.0 -m
   "1.0.0"` and `git push origin 1.0.0`. The Release workflow checks that the
   tag, the TOC and the changelog agree, runs the tests, and uploads the zip to
   GitHub Releases and CurseForge. It needs the `CF_API_KEY` repository secret.

Running the Release workflow by hand does a dry run that builds the zip and
uploads nothing. `Tools/package.sh` builds the same zip locally.
