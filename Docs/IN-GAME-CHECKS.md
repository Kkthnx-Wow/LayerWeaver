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
- Options, then Back: the layer list shows any layer read while Options was
  open.
- Disconnect during the short nameplate read (forced plates): after the next
  login, friendly nameplates are back to your setting.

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
