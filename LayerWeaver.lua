-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Entry point, loaded last. Wires the layer-change callback, the layer
-- channel join on Classic Era and TBC, and the keybinding labels, and exposes
-- NS for Bindings.xml.

local ADDON, NS = ...

-- The TOC's ## Version is the one place the version is written.
do
    local get = (type(C_AddOns) == "table" and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    NS.VERSION = (type(get) == "function" and NS.safeStr(get, ADDON, "Version")) or "?"
end

_G.BINDING_HEADER_LAYERWEAVER = "LayerWeaver"
_G.BINDING_NAME_LAYERWEAVER_SWAP = NS.L["Swap Layer (or Stop / Leave)"]
_G.BINDING_NAME_LAYERWEAVER_PANEL = NS.L["Toggle LayerWeaver Panel"]
_G.BINDING_NAME_LAYERWEAVER_HOST = NS.L["Toggle Hosting"]

NS.layerSetChangedCallback(function(newId, entry)
    if NS.hostOnLayerChanged then NS.hostOnLayerChanged(newId, entry and entry.zone) end
    if NS.requestOnLayerChanged then NS.requestOnLayerChanged(newId) end
    if NS.noticeLayerChanged then NS.noticeLayerChanged(newId, entry and entry.zone) end
    if NS.onRefresh then NS.onRefresh() end
end)

-- Runs from a click, since joining a channel needs a hardware event.
function NS.sendJoins()
    if NS.FOREVER then return end
    if NS.hostIsHosting() and NS.layerChannelId() == nil then NS.joinLayerChannel() end
end

_G.LayerWeaver = NS
