<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# LayerWeaver

LayerWeaver shows which layer you are on, finds another player to move you to
a different one, and lets you host swaps for others. It runs on WoW Forever,
Classic Era and TBC Anniversary.

## What it does

- **Shows your layer.** It reads the layer from creatures around you, needs
  two of them to agree before it trusts a reading, and puts the result on the
  panel, the mini bar, the minimap button and creature tooltips.
- **Swaps you.** Press Swap Layer and it asks players in your zone, or only
  your guild, for an invite. An invite from someone on your own layer is turned
  down when the client can tell, and on Forever the host group is left on its
  own once you have moved.
- **Hosts for others.** Turn Host on and it answers other players' asks with an
  invite. Guests leave once they have moved, and turning Host off or
  `/lw kick` removes any who stay. It pauses in combat, in queues and while
  your own ask is running.
- **Tracks the zone cap.** The game allows only a few layer moves per zone in
  an hour. LayerWeaver counts yours and shows when the next one frees up.

## Getting started

Type `/lw` to open the panel. Swap Layer asks for a move, and Host turns
hosting on or off. Right-click the mini bar or the minimap button for a quick
menu, and use Options on the panel for everything else.

## Commands

| Command | Action |
| --- | --- |
| `/lw` | Open or close the panel. |
| `/lw swap` | Ask for a different layer. |
| `/lw swap <letter>` | Ask for a layer seen in this zone. |
| `/lw stop` | Stop the current ask. |
| `/lw guild` | Ask only your guild. |
| `/lw host`, `/lw on`, `/lw off` | Toggle hosting, or set it. |
| `/lw kick` | Remove guests LayerWeaver invited. |
| `/lw mini`, `/lw minimap` | Toggle the mini bar or the minimap button. |
| `/lw cap` | Show the zone cap and when it resets. |
| `/lw status` | Show your layer, host state and counts. |
| `/lw guildonly` | Host for guild members only. |
| `/lw words`, `/lw block`, `/lw blacklist` | Manage your ask words, blocked words and players you never invite. |
| `/lw tooltip`, `/lw alert`, `/lw mute` | Toggle the tooltip line, the layer change alert and the hosting sound mute. |
| `/lw delay [seconds]` | Set how long to wait before leaving a host's group. |
| `/lw stats [reset]` | Show session and lifetime counts. |
| `/lw help` | List every command. |

Key bindings for Swap, the panel and Host are under the LayerWeaver header in
the game's Key Bindings.

## Languages

English, German, Spanish, French, Italian, Korean, Brazilian Portuguese,
Russian, and Simplified and Traditional Chinese.

## License

Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. See
`LICENSE.txt`. The libraries in `Libs` keep their own authors' terms.
