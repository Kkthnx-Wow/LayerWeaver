<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# LayerWeaver

<img src="Art/LayerWeaver-icon-400.png" alt="LayerWeaver logo" width="160">

LayerWeaver shows which layer you are on, finds another player to move you to
a different one, and lets you host swaps for others. It runs on WoW Forever,
Classic Era and TBC Anniversary.

## What it does

### Shows your layer

It reads your layer from the creatures around you and trusts a reading only
once two of them agree. You see the result on the panel, the mini bar, the
minimap button and creature tooltips. A message and a sound for when it changes
inside a zone are in Options, off until you turn them on.

### Moves you to another one

Swap Layer asks the players in your zone for an invite, and Ask Guild asks only
your guild. An invite from someone on your own layer is turned down when the
client can tell. On Forever you leave the host's group on your own once you
have moved.

The game allows only a few layer moves per zone in an hour. LayerWeaver counts
yours and shows when the next one frees up.

### Hosts swaps for others

Turn Host on and it answers other players' asks with an invite. Guests leave
once they have moved, and turning Host off or `/lw kick` removes any who stay.
It pauses in combat, in queues and while your own ask is running.

## The windows

The panel (`/lw`) looks like one of the game's own windows and has two tabs on
its right edge:

- Layers has your layer in large type, the swap button, the zone swaps you have
  left, and a card for each layer you have seen in this zone. Click a card to
  ask for that layer.
- Options has the switches for swapping, hosting, alerts, the mini bar and the
  minimap button.

The mini bar is small and movable. It holds your layer's letter, the hosting
state, the zone swaps left and a swap button. Right-click it or the minimap
button for a quick menu.

If you use [TonalUI](https://github.com/Kkthnx-Wow/TonalUI) 1.3.0 or newer,
the windows take on its look.

## Install

1. Download the zip from the
   [releases](https://github.com/Kkthnx-Wow/LayerWeaver/releases).
2. Put the `LayerWeaver` folder into the `Interface\AddOns` folder of your
   game version, for example `World of Warcraft\_forever_\Interface\AddOns`.
3. Start the game and type `/lw`.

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
