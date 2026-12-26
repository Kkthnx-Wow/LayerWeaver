<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# Commands

`/lw` and `/layerweaver` run the same handler. An unknown command prints
`Unknown command. Type /lw help for options.`, and `/lw help` prints the
command list.

| Command | Action |
| --- | --- |
| `/lw` | Toggle the panel. |
| `/lw swap` | Ask the zone for a different layer. |
| `/lw swap <letter>` | Ask for a layer letter seen in this zone. |
| `/lw swap <number>` | Ask for a NovaWorldBuffs layer number seen in this zone (Classic Era and TBC Anniversary). |
| `/lw stop` | Stop the current swap request. |
| `/lw guild` | Ask only your guild for a swap. |
| `/lw host` | Toggle hosting swaps for other players. |
| `/lw on`, `/lw off` | Turn hosting on or off. |
| `/lw kick` | Remove guests LayerWeaver invited. |
| `/lw mini`, `/lw bar` | Toggle the mini bar. |
| `/lw minimap` | Toggle the minimap button. |
| `/lw cap` | Report the zone swap cap and its reset time. |
| `/lw status` | Report the current layer, host state and request counts. |
| `/lw anarchy` | Toggle LayerAnarchy interop. While LayerAnarchy is loaded it does the talking, and the command says so instead. |
| `/lw guildonly` | Toggle hosting for guild members only. Other askers are told no host is free. |
| `/lw words [add\|del <word>]` | List, add or remove your own ask words. One word, 2 to 24 letters. A message with one of them counts as a layer ask. Latin words match as whole words, words in other scripts match anywhere in the line. |
| `/lw block [add\|del <text>]` | List, add or remove blocked words, 2 to 40 characters without punctuation. An ask that holds one is ignored. A single Latin word matches as a whole word, and any entry with a space, a digit or another script matches anywhere in the line. |
| `/lw blacklist [add\|del <name>]` | List, add or remove players you never invite. A bare name matches that player on any realm. |
| `/lw tooltip` | Toggle the layer line on creature tooltips. On by default. |
| `/lw alert` | Toggle the message and sound when your layer changes inside a zone. |
| `/lw mute` | Toggle muting the invite chime and the voice lines for a full party or a player already in a group while you host. |
| `/lw delay [seconds]` | Set the auto-leave wait to 2, 4, 6, 8, 10, 15 or 20 seconds, or step to the next one. |
| `/lw stats [reset]` | Report this session's and the lifetime counts, or reset the lifetime counts. |
| `/lw log [count]` | List the newest saved log entries, 5 by default and at most 50. |
| `/lw help` | List the commands. |

A specific ask that cannot be met prints a reply and returns: `No Layer B
seen in this zone yet.`, `No layer 3 seen in this zone yet.`, `Layer numbers
are not available on Forever. Use a layer letter.`, and `Use /lw swap <letter>
or /lw swap <number>.` for any other argument. The one
exception is Forever private builds, where layer letters are local to each
build: `/lw swap <letter>` says so and asks for any other layer instead.

## Saved log

`NS.log` writes to a ring buffer in `LayerWeaverDB.log`. Between trims it holds
at most `NS.LOG_CAP` entries; one trim leaves `NS.LOG_MAX` entries and drops
the oldest. A saved log that is not a table is replaced on the next write, and
an entry that is not a table with a string `kind` is skipped rather than
printed.

`/lw log` prints the stored count and the newest readable entries as
`HH:MM:SS  kind  payload`. Payload values print with `tostring`, so a corrupt
table value shows as `table: 0x...`, and an entry without a usable timestamp
prints `?` in its place. An empty log prints `Log is empty.`, and when
entries exist but none can be shown the command prints `none readable`.

## Lists and limits

Each list holds at most 50 entries, the blacklist 100. Entries are stored in
lower case, and the saved lists are checked on load, so a damaged entry is
dropped rather than used. Built-in blocked words still apply when your own
ask word is present.
