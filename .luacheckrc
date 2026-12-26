-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.

-- LayerWeaver lint policy.
-- `read_globals` is the WoW/API surface this addon is allowed to read. Add a
-- name here only when the code deliberately uses it; do not silence an
-- accidental global.
std = "lua51"
codes = true
max_line_length = 200

-- Writable project globals. Everything else lives on NS or in a local.
globals = {
    "LayerWeaver",
    "LayerWeaverDB",
    "SLASH_LAYERWEAVER1",
    "SLASH_LAYERWEAVER2",
    "UISpecialFrames",
    "SlashCmdList",
}

-- WoW API and Lua environment names read by this addon.
read_globals = {
    "AcceptGroup",
    "C_AddOns",
    "C_CVar",
    "C_ChatInfo",
    "C_DateAndTime",
    "C_FriendList",
    "C_GuildInfo",
    "C_LFGList",
    "C_Map",
    "C_PartyInfo",
    "C_Timer",
    "C_UnitAuras",
    "ChatFrameUtil",
    "ChatFrame_AddMessageEventFilter",
    "ChatFrame_OpenChat",
    "Constants",
    "CreateFrame",
    "DEFAULT_CHAT_FRAME",
    "DeclineGroup",
    "Enum",
    "EventRegistry",
    "GameFontNormal",
    "GameTooltip",
    "GetBattlefieldStatus",
    "GetAddOnMetadata",
    "GetBuildInfo",
    "GetCVar",
    "GetChannelDisplayInfo",
    "GetChannelList",
    "GetChannelName",
    "GetClassInfo",
    "GetEvictionTimeRemaining",
    "GetGuildInfo",
    "GetGuildRosterInfo",
    "GetInstanceInfo",
    "GetLFGMode",
    "GetLocale",
    "GetLootMethod",
    "GetMaxBattlefieldID",
    "GetNormalizedRealmName",
    "GetNumDisplayChannels",
    "GetNumGroupMembers",
    "GetNumGuildMembers",
    "GetRealZoneText",
    "GetRealmName",
    "GetServerTime",
    "GetTime",
    "GuildRoster",
    "InCombatLockdown",
    "InviteUnit",
    "IsInGroup",
    "IsInGuild",
    "IsInInstance",
    "IsInRaid",
    "IsShiftKeyDown",
    "JoinChannelByName",
    "JoinPermanentChannel",
    "JoinTemporaryChannel",
    "LeaveChannelByName",
    "LeaveParty",
    "LibStub",
    "MenuUtil",
    "MuteSoundFile",
    "NUM_LE_LFG_CATEGORYS",
    "NWB_CurrentLayer", -- external LayerAnarchy / NWB bridge
    "PanelTemplates_SetNumTabs",
    "PanelTemplates_SetTab",
    "PlaySound",
    "RegisterAddonMessagePrefix",
    "ReloadUI",
    "SLASH_GUILD1",
    "SendChatMessage",
    "SetCVar",
    "SetLootMethod",
    "SOUNDKIT",
    "ScrollUtil",
    "StaticPopup_FindVisible",
    "StaticPopup_Hide",
    "TooltipDataProcessor",
    "UIErrorsFrame",
    "UIParent",
    "UninviteUnit",
    "UnitExists",
    "UnitFactionGroup",
    "UnitGUID",
    "UnitIsDeadOrGhost",
    "UnitIsGroupLeader",
    "UnitName",
    "UnitOnTaxi",
    "UnitPlayerControlled",
    "UnitPosition",
    "UnmuteSoundFile",
    "bit",
    "date",
    "geterrorhandler",
    "issecretvalue",
    "strsplit",
    "time",
    "tinsert",
    "wipe",
}

-- Vendored code, generated references and the mock/test tree are not our lint
-- target. The addon files themselves are checked by `luacheck .`.
exclude_files = {
    "Libs/**",
    "Reference/**",
    ".tools/**",
    "Tests/**",
}

-- A translation is one long sentence per line, so splitting it would hurt
-- more than the long line does.
files["Locales/*.lua"] = { max_line_length = false }
