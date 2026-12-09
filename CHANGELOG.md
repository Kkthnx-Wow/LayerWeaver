<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# Changelog

## 1.0.0

The first public release, for WoW Forever, Classic Era and TBC Anniversary.

### Your layer

- Reads your layer from the creatures around you and trusts a reading only
  once two of them agree.
- Shows it on the panel, a movable mini bar, the minimap button and creature
  tooltips (`/lw tooltip`).
- A message and sound when your layer changes inside a zone (`/lw alert`).
- Counts your layer moves against the zone cap of 10 per hour and shows when
  the next one frees up (`/lw cap`).

### Swapping

- Swap Layer asks players in your zone for an invite, and Ask Guild asks only
  your guild (`/lw swap`, `/lw guild`).
- Asks for a specific layer you have already seen in the zone
  (`/lw swap <letter>`).
- Accepts only an invite your own ask earned, and never turns down a friend or
  guildmate. On Forever it also turns down a host who shares your layer. Auto
  accept can be switched off.
- On Forever it leaves the host's group on its own once you have moved. The
  wait is adjustable from 2 to 20 seconds (`/lw delay`).
- Holds the ask back while you are dead, in combat, on a flight path, in an
  instance, in a group or at the zone cap.

### Hosting

- Answers other players' asks with an invite while Host is on (`/lw host`).
- Pauses in combat, in a dungeon or battleground queue and while your own ask
  is running.
- Can host for guild members only (`/lw guildonly`).
- Your own ask words, blocked words and a blacklist of players you never
  invite (`/lw words`, `/lw block`, `/lw blacklist`).
- Mutes the invite chime and group voice lines while you host (`/lw mute`).
- Removes the guests it invited with Kick, `/lw kick` or by turning Host off.
- Session and lifetime counts (`/lw stats`).

### Everything else

- A quick menu on right-click of the mini bar and the minimap button.
- Key bindings for Swap, the panel and Host.
- Translations for German, Spanish, French, Italian, Korean, Brazilian
  Portuguese, Russian, and Simplified and Traditional Chinese.

### Known issues

- Classic Era and TBC Anniversary have had less in-game testing than Forever.
