<!-- LayerWeaver. Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved. -->

# In-game checks

The headless suite checks the logic against a fake client and the LayerAnarchy
harness checks the interop protocol. These are the things only the live client
can answer. Run `/console scriptErrors 1` and `/console taintLog 1` first, then
check `Logs/taint.log` for LayerWeaver afterwards. Use `/lw log 20` to see what
the addon decided.

## Quick `/dump` answers

- `/dump C_ChatInfo.GetGeneralChannelLocalID()` right after a fresh login, and
  again 5 s later (does General exist before LayerAnarchy joins?)
- `/dump GetChannelName(1)` after a fresh login with hosting on (General must
  still hold `/1`)
- `/dump ERR_INVITED_TO_GROUP_SS, ERR_INVITED_ALREADY_IN_GROUP_SS` on a
  non-English client (are the placeholders numbered, like `%1$s`?)

## Party and swaps

- Join an ordinary party (not a host). Members change zone and log off: the
  layer reading must not reset, and on Classic and TBC the NWB number must
  still tag the layer.
- Ask with no layer known yet (`/lw guild` right after a loading screen), join
  a host on your own layer: no "Swapped" message, and the cap is not charged.
- Join a host, then cross a zone border before the move lands: no "Swapped".
- Swap normally on Forever: "Swapped" appears after the transfer, the cap
  counts one move, auto-leave runs.

## Channels and hosting

- Classic or TBC, not in the layer channel: Swap Layer shows "Joining the
  layer channel...", then "Joined" once `/chatlist` lists it. With the channel
  limit full, it says the join failed.
- Classic or TBC while chat-silenced (or with the layer channel muted for
  you): Swap Layer ends after 5 seconds with "did not show in chat".
- Fresh login with hosting on: `/chatlist` shows General on `/1`, and the
  LayerAnarchy channels after it.
- `/reload` with hosting off while LayerAnarchy channels are joined: they are
  left after the reload, not kept for the session.
- In a dungeon boss fight with a custom channel active: no "secret keys" error
  from Send.lua or Anarchy.lua in BugSack.

## Blacklist and options

- Forever: `/lw blacklist add <first name>`, have that player (with a surname)
  ask: `/lw log` shows "blacklisted".
- Options tab, then Layers tab: the list shows any layer read while Options was
  open.
- Disconnect during the short nameplate read (forced plates): after the next
  login, friendly nameplates are back to your setting.

## Windows

Do these at UI scale 0.64 and 1.0, on Forever and on Classic Era or TBC.

- `/lw`: the portrait shows the logo, both tabs sit on the right edge with a
  tooltip each, and no text touches a border or another text. Escape and the X
  close it.
- The swaps bar is framed like a reputation bar, green, amber from three left,
  and says when the cap resets at none.
- Walk until a third layer shows: the window grows downward by one card and the
  buttons do not move. With more than five, the list scrolls one card a notch.
- Drag it to every screen edge: the window and its tabs stay on the screen.
  `/reload`: it returns to the same place.
- Options tab: the scroll bar shows only when the rows do not fit. Click each
  label as well as each box. The tick is yellow and the row lights up.
  `/reload` keeps every choice.
- Open the panel during a party invite: the invite popup stays on top.
- Right-click the mini bar and the minimap button: the menu opens at the cursor
  and closes on a click elsewhere. Flip a switch: the check mark follows.
- Swap icon on the cards and the mini bar: an orc on a Horde character, a human
  on an Alliance one.
- Start an ask: the mini bar icon turns yellow and fades in and out, and gets
  its colors back when the ask ends. With no zone swaps left it is red.
- Mini bar: a long line makes it grow to the left, the swap icon stays put.
- A camp aura (Forever): hosting pauses at your own camp with either aura.
- `/run UpdateAddOnMemoryUsage() print(GetAddOnMemoryUsage("LayerWeaver"))` a few
  minutes apart, with the mini bar on and off: the number settles.
- deDE, frFR or ruRU: button labels and option rows are not cut in a way that
  hides their meaning.

## Taint

Run these with `/console taintLog 1`, then read `Logs/taint.log` after a
`/reload`.

- Auto accept on: ask for a swap and accept a host invite. No `StaticPopup` or
  `inviteAccepted` line names LayerWeaver.
- Start an ask that sends /who. Then open the Who list, run your own /who and
  invite from the list. No `FriendsFrame` or `WhoList` line names LayerWeaver.

## Translated clients

- On deDE, ruRU or zhCN, receive a party invite while an ask runs: the quiet
  filter hides the line, or `/lw log` shows the inviter's name.

## After every change

- `/reload`, toggle Host on and off, enter and leave combat, change zones,
  `/reload` again. No Lua error, no taint line for LayerWeaver.
- Swap once on Forever: "(new)" and the gold mini bar letter go away after a minute.
- Panel with two, then six layers: the swap bar, the buttons and the cards share
  one left and one right edge, and the scroll arrows end where the buttons do.
