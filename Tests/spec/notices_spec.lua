-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The layer change alert and the group sound mute.

-- Stubs land on a child table, so other specs keep the shared mock as it was.
local NS = setmetatable({}, { __index = require("Tests.wow_mock") })
local listeners = {}
NS.hostAddHostingListener = function(fn)
    listeners[#listeners + 1] = fn
end
local hosting = false
NS.hostIsHosting = function()
    return hosting
end
NS.layerSame = function(a, b)
    return a == b
end
NS.layerLabel = function(id)
    return "Layer " .. id
end
assert(loadfile("UI/Theme.lua"))("LayerWeaver", NS)
assert(loadfile("UI/Notices.lua"))("LayerWeaver", NS)

describe("layer change alert", function()
    local toasts, sounds, saved
    before_each(function()
        toasts, sounds = {}, {}
        saved = { UIErrorsFrame = _G.UIErrorsFrame, PlaySound = _G.PlaySound }
        _G.UIErrorsFrame = {
            AddMessage = function(_, text)
                toasts[#toasts + 1] = text
            end,
        }
        _G.PlaySound = function(kit)
            sounds[#sounds + 1] = kit
        end
        _G.LayerWeaverDB = { alertToast = true, alertSound = true }
    end)
    after_each(function()
        _G.UIErrorsFrame, _G.PlaySound = saved.UIErrorsFrame, saved.PlaySound
        _G.LayerWeaverDB = nil
    end)

    it("stays quiet on a first read and on a new zone", function()
        NS.noticeLayerChanged("A", "Elwynn Forest")
        NS.noticeLayerChanged("B", "Westfall")
        assert.are.equal(0, #toasts)
        assert.are.equal(0, #sounds)
    end)

    it("alerts on a change inside one zone, once per change", function()
        NS.noticeLayerChanged("C", "Westfall")
        NS.noticeLayerChanged("C", "Westfall")
        assert.are.equal(1, #toasts)
        assert.are.equal("Now on Layer C", toasts[1])
        assert.are.equal(1, #sounds)
    end)

    it("does nothing while both settings are off", function()
        _G.LayerWeaverDB = {}
        NS.noticeLayerChanged("D", "Westfall")
        assert.are.equal(0, #toasts)
        assert.are.equal(0, #sounds)
    end)
end)

describe("group sound mute", function()
    local muted, saved
    before_each(function()
        muted = {}
        saved = { Mute = _G.MuteSoundFile, Unmute = _G.UnmuteSoundFile }
        _G.MuteSoundFile = function(id)
            muted[id] = true
        end
        _G.UnmuteSoundFile = function(id)
            muted[id] = nil
        end
    end)
    after_each(function()
        NS.noticeRestoreSounds()
        _G.MuteSoundFile, _G.UnmuteSoundFile = saved.Mute, saved.Unmute
        _G.LayerWeaverDB = nil
        hosting = false
    end)

    it("mutes only while the setting is on and we host", function()
        _G.LayerWeaverDB = { muteGroupSounds = true }
        NS.noticeSyncSounds()
        assert.is_nil(next(muted))
        hosting = true
        for _, fn in ipairs(listeners) do
            fn(true)
        end
        assert.is_true(muted[567451])
        hosting = false
        NS.noticeSyncSounds()
        assert.is_nil(next(muted))
    end)

    it("unmutes on logout", function()
        _G.LayerWeaverDB = { muteGroupSounds = true }
        hosting = true
        NS.noticeSyncSounds()
        assert.is_true(muted[567451])
        NS.noticeRestoreSounds()
        assert.is_nil(next(muted))
    end)

    it("does nothing on a client without the mute call", function()
        _G.MuteSoundFile, _G.UnmuteSoundFile = nil, nil
        _G.LayerWeaverDB = { muteGroupSounds = true }
        hosting = true
        NS.noticeSyncSounds()
        assert.is_false(NS.noticeCanMute())
    end)
end)
