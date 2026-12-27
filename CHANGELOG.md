<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# Changelog

## 1.1.0

### Fixed

- On Forever, a swap in a quiet spot was forgotten when no creature showed the
  new layer within a minute. The server's word now counts, so the moves left
  in the zone are right.
- After a swap the button is free for the next one as soon as you have left the
  group. It used to say Stop until the new layer was read.
- In an ordinary party, every roster or loot change was treated as joining a
  host. On Classic and TBC that wiped the layer votes and held back NWB layer
  numbers again and again.
- A swap is no longer reported when you only cross into another zone while in
  the host group. On Forever, an ask that started with no layer reading now
  waits for the server's transfer before it counts as a swap.
- "Resets in" for the zone cap is right when more moves are stored than the
  cap allows.
- Creatures seen during an earlier layer transfer can count toward a layer
  reading again after a wait.
- A disconnect during the short nameplate read no longer leaves friendly
  nameplates switched on after the next login.
- A blacklisted Forever player is matched by first name when their surname
  comes with it.
- LayerAnarchy channels kept across a reload are now left when hosting is
  off, instead of staying joined for the session.
- LayerAnarchy hosts that report a subzone map are now picked for a direct ask.
- Invite and refusal lines from clients that use numbered placeholders are
  recognized, and the player name is read from the right place when a
  translation reorders them.
- LayerAnarchy channels wait up to 15 seconds after login for the zone's
  General channel, so they no longer take /1 from it.
- Coming back from Options redraws the layer list.
- The Options checkbox no longer shows the minimap button as on when the icon
  libraries are missing.
- An error in one login or logout step no longer skips the rest, so layers and
  zone cap moves are still saved.
- An invite the game refused no longer counts as a guest, holds a slot or
  blocks asking that player again.
- Players skipped by a send throttle during a zone search are asked in the
  next round.
- A nameplate setting the game refused to restore is tried again at the next
  login.
- Turning the minimap button on or off without the icon libraries no longer
  changes the saved setting.
- Swap Layer checks the layer channel join before saying "Joined". When the
  game refuses the join, it says so and how to join by hand.
- An ask typed into chat that never shows up there ends after 5 seconds with a
  notice, instead of waiting 30 seconds for invites that cannot come.
- When the chat box cannot be opened, the request shows the line to type
  instead of saying it is in your chat box.

### Changed

- Other addons can dress LayerWeaver's windows. TonalUI 1.3.0 does, with its
  own cards, colors and icons.
- The panel now looks like one of the game's own windows. Your layer is in large
  type at the top, with one big swap button and a card for each known layer that
  says when you last saw it. The window is only as tall as its cards need.
- New painted logo and options, swap and leave icons that fade into the window
  behind them. The swap icon is an orc for the Horde and a human for the Alliance.
- Known Layers starts with the layer you are on, then the ones seen last.
- The line under the buttons says why a swap cannot work right now, such as in an
  instance or with no zone swaps left, instead of "Ready".
- Clicking a layer while in a host's group no longer leaves that group.
- Auto Accept is in Options too, and Options shows every row without scrolling.
- "(new)" goes away a minute after a swap instead of staying until the next one.
- Layers and Options are tabs on the panel's right edge, and the zone swaps left
  are drawn like a reputation bar.
- Hosting says in words whether it is on, paused and why.
- Options rows match the game's own Options: label left, box right, and the whole
  row lights up and can be clicked.
- A step button in Options is off while the option it belongs to is off.
- The quick menu is the game's own context menu. It opens at the cursor, and
  its switches show a check mark and stay open while you change them.
- The mini bar shows your layer's letter in large type beside the hosting state and
  the zone swaps left, and grows to the left so its swap button stays where it is.
- Hosting checks the two camp auras directly instead of reading up to 21 auras.
- Idle refreshes redraw nothing that has not changed, and the saved log keeps
  at most 500 entries.
- Clearer wording for the list entry error, the combat pause and mute sound
  tooltips, and the LayerAnarchy option, now "Host for LayerAnarchy".

### Safety checks

- The chat filters skip a channel name the game hides from addons.
- The saved log keeps only plain text, numbers and true/false values.
- Countdowns, NWB layer numbers and map lookups refuse NaN, infinite or
  missing values.
- Errors in the nameplate read and in guild ask notes now show as Lua errors
  instead of being dropped.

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
