local addonName, ns = ...

ns.addonName = addonName
ns.DEFAULTS = {
    enabled = true,
    syncPlan = true,
    syncWaypoint = true,
    autoSyncMilestones = false,
    showTrackerBadges = true,
    holdUpAlerts = true,
    hideUIWhenSolo = false,
    showChatMessages = true,
    showMinimapButton = true,
    minimapAngle = 205,
    debug = false,
}

local function SafeBoolean(value, fallback)
    if type(value) == "boolean" then
        return value
    end
    return fallback
end

local function SafeAngle(value, fallback)
    if type(value) == "number" and value == value and value > -math.huge and value < math.huge then
        return value % 360
    end
    return fallback
end

function ns:InitDB()
    if type(QuestonPartySyncDB) ~= "table" then
        QuestonPartySyncDB = {}
    end
    for key, defaultVal in pairs(self.DEFAULTS) do
        if type(defaultVal) == "boolean" then
            QuestonPartySyncDB[key] = SafeBoolean(QuestonPartySyncDB[key], defaultVal)
        elseif type(defaultVal) == "number" then
            QuestonPartySyncDB[key] = SafeAngle(QuestonPartySyncDB[key], defaultVal)
        end
    end
    self.db = QuestonPartySyncDB
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")
        ns:InitDB()
        if ns.Settings and type(ns.Settings.Initialize) == "function" then
            ns.Settings:Initialize()
        end
        if ns.Transport and ns.Protocol then
            ns.Transport:Register(ns.Protocol.PREFIX)
        end
    elseif event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        if ns.ManualSync and type(ns.ManualSync.Initialize) == "function" then
            ns.ManualSync:Initialize()
        end
        if ns.Presence and type(ns.Presence.Initialize) == "function" then
            ns.Presence:Initialize()
        end
        if ns.QuestDiff and type(ns.QuestDiff.Initialize) == "function" then
            ns.QuestDiff:Initialize()
        end
        if ns.ChainSync and type(ns.ChainSync.Initialize) == "function" then
            ns.ChainSync:Initialize()
        end
        if ns.HoldUp and type(ns.HoldUp.Initialize) == "function" then
            ns.HoldUp:Initialize()
        end
        if ns.AutoSync and type(ns.AutoSync.Initialize) == "function" then
            ns.AutoSync:Initialize()
        end
        if ns.RowBadges and type(ns.RowBadges.Initialize) == "function" then
            ns.RowBadges:Initialize()
        end
        if ns.Minimap and type(ns.Minimap.Initialize) == "function" then
            ns.Minimap:Initialize()
        end
        if ns.QuestonHook and type(ns.QuestonHook.Initialize) == "function" then
            ns.QuestonHook:Initialize()
        end
        if ns.Lifecycle and type(ns.Lifecycle.Initialize) == "function" then
            ns.Lifecycle:Initialize()
        end
    end
end)

function _G.QuestonPartySync_OnAddonCompartmentClick(_, buttonName)
    if buttonName == "RightButton" then
        if ns.Minimap and type(ns.Minimap.OpenMenu) == "function" then
            ns.Minimap:OpenMenu(UIParent)
        end
    elseif ns.PartyHub then
        ns.PartyHub:Toggle()
    end
end

function _G.QuestonPartySync_RunBinding(action)
    if action == "action" then
        if ns.ManualSync then
            ns.ManualSync:ActionForRole()
        end
    elseif action == "hub" then
        if ns.PartyHub then
            ns.PartyHub:Toggle()
        end
    elseif action == "menu" then
        if ns.Minimap and type(ns.Minimap.OpenMenu) == "function" then
            ns.Minimap:OpenMenu(UIParent)
        end
    elseif action == "plan" or action == "guide" then
        if ns.ManualSync then
            ns.ManualSync:PushPlan(false)
        end
    elseif action == "waypoint" then
        if ns.ManualSync then
            ns.ManualSync:PushWaypoint(false)
        end
    end
end
