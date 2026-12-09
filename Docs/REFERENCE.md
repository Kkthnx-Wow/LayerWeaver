<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# API and UI References

The addon targets Classic Era, Forever and TBC Anniversary. Prefer the exact
client build over a generic wiki when checking a signature, an event payload or
a protected call.

## Blizzard UI source from the running client

Use the client's own export so the code matches the build you are testing:

```text
/console exportInterfaceFiles code
```

The client writes the exported interface source into its install directory and
prints the location. Point the workspace at that folder, for example:

```bash
export WOW_UI_SOURCE="C:/Program Files (x86)/World of Warcraft/_classic_era_/Interface/AddOns"
```

Read the FrameXML, widget mixins and `Blizzard_APIDocumentationGenerated` files
from that export before hooking a Blizzard frame. Exported game code is
copyrighted and must stay local; `Reference/` is ignored by Git for this reason.

## Ketho annotations

Ketho's VS Code extension ships LuaLS annotations for the WoW Lua 5.1
environment, including API signatures, widget methods, events, enums and
deprecation tags:

- <https://github.com/Ketho/vscode-wow-api>

Clone it locally when a type-accurate signature matters:

```bash
Tools/fetch-references.sh
```

The files land in `Reference/vscode-wow-api` and are not committed. The clone
includes the generated `Annotations/Core` tree and the FrameXML annotation
submodule (46 MB locally). `.luarc.json` points LuaLS at
`Reference/vscode-wow-api/Annotations` and pins the runtime to Lua 5.1, so the
annotations are available to the editor without copying them into `Core/`. The
extension is the annotation source; it is not a replacement for the exported
FrameXML when checking what a specific client actually loaded.

## UI source mirrors

These are useful when you need a searchable Blizzard tree before launching the
game, but they may not match the exact build on the realm:

- Retail UI: <https://github.com/Gethe/wow-ui-source>
- Forever UI: <https://github.com/Ketho/wow-ui-source-forever>

Check the branch or tag against `GetBuildInfo()` before trusting a mirror. The
in-game export above is authoritative for the client you are running.

## MCP and editor setup

No WoW API MCP server is configured for this workspace. The enforced local
workflow is:

1. Export the running client's UI source and keep the path in `WOW_UI_SOURCE`.
2. Keep Ketho annotations in `Reference/` for the editor's Lua language server.
3. Run `luacheck` after every edit; it catches missing locals and accidental
   globals even when the editor is not open.
4. Use `Tests/run.lua` for pure Lua logic (see `Docs/TESTING.md`); use the
   in-game checks in `Docs/TESTING.md` for frames, taint, events and SavedVariables.

If an API MCP is added later, prefer its pinned signature over a remembered
call, and still verify the call against the exported client source.
