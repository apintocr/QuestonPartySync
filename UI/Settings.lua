local addonName, ns = ...

local SettingsMod = {}
ns.Settings = SettingsMod

SettingsMod.category = nil

function SettingsMod:Initialize()
    if self.category then
        return
    end
    local L = ns.L
    if not (Settings and Settings.RegisterVerticalLayoutCategory
        and Settings.RegisterAddOnSetting and Settings.CreateCheckbox
        and Settings.RegisterAddOnCategory) then
        ns.Log:Warn(L.OPTIONS_UNAVAILABLE)
        return
    end

    local category = Settings.RegisterVerticalLayoutCategory(L.ADDON_TITLE)
    self.category = category

    local function AddCheckbox(key, label, tooltip, defaultVal)
        local setting = Settings.RegisterAddOnSetting(
            category,
            addonName .. "_" .. key,
            key,
            ns.db,
            Settings.VarType.Boolean,
            label,
            defaultVal
        )
        Settings.CreateCheckbox(category, setting, tooltip)
        return setting
    end

    local enabledSetting = AddCheckbox("enabled", L.OPT_ENABLED, L.OPT_ENABLED_TIP, ns.DEFAULTS.enabled)
    enabledSetting:SetValueChangedCallback(function()
        if ns.Lifecycle then
            ns.Lifecycle:Evaluate("setting_enabled")
        end
    end)

    AddCheckbox("syncPlan", L.OPT_SYNC_PLAN, L.OPT_SYNC_PLAN_TIP, ns.DEFAULTS.syncPlan)
    AddCheckbox("syncWaypoint", L.OPT_SYNC_WAYPOINT, L.OPT_SYNC_WAYPOINT_TIP, ns.DEFAULTS.syncWaypoint)
    AddCheckbox("autoSyncMilestones", L.OPT_AUTO_MILESTONES, L.OPT_AUTO_MILESTONES_TIP, ns.DEFAULTS.autoSyncMilestones)

    local badgesSetting = AddCheckbox("showTrackerBadges", L.OPT_TRACKER_BADGES, L.OPT_TRACKER_BADGES_TIP, ns.DEFAULTS.showTrackerBadges)
    badgesSetting:SetValueChangedCallback(function()
        if ns.RowBadges then
            ns.RowBadges:RequestRefresh()
        end
    end)

    AddCheckbox("holdUpAlerts", L.OPT_HOLDUP_ALERTS, L.OPT_HOLDUP_ALERTS_TIP, ns.DEFAULTS.holdUpAlerts)

    local soloSetting = AddCheckbox("hideUIWhenSolo", L.OPT_HIDE_SOLO, L.OPT_HIDE_SOLO_TIP, ns.DEFAULTS.hideUIWhenSolo)
    soloSetting:SetValueChangedCallback(function()
        if ns.Minimap then ns.Minimap:UpdateVisibility() end
        if ns.QuestonHook then ns.QuestonHook:Refresh() end
    end)

    local minimapSetting = AddCheckbox("showMinimapButton", L.OPT_MINIMAP_BUTTON, L.OPT_MINIMAP_BUTTON_TIP, ns.DEFAULTS.showMinimapButton)
    minimapSetting:SetValueChangedCallback(function(_, value)
        if ns.Minimap and type(ns.Minimap.SetShown) == "function" then
            ns.Minimap:SetShown(value == true)
        end
    end)

    AddCheckbox("showChatMessages", L.OPT_CHAT_MESSAGES, L.OPT_CHAT_MESSAGES_TIP, ns.DEFAULTS.showChatMessages)
    AddCheckbox("debug", L.OPT_DEBUG, L.OPT_DEBUG_TIP, ns.DEFAULTS.debug)

    Settings.RegisterAddOnCategory(category)
end

function SettingsMod:Open()
    local L = ns.L
    if InCombatLockdown and InCombatLockdown() then
        ns.Log:Warn(L.CANNOT_OPEN_IN_COMBAT)
        return
    end
    if self.category and Settings and type(Settings.OpenToCategory) == "function" then
        Settings.OpenToCategory(self.category:GetID())
    else
        ns.Log:Warn(L.OPTIONS_UNAVAILABLE)
    end
end

SLASH_QUESTONPARTYSYNC1 = "/qps"
SLASH_QUESTONPARTYSYNC2 = "/questonsync"
SlashCmdList.QUESTONPARTYSYNC = function(msg)
    local L = ns.L
    local cmd, arg = tostring(msg or ""):match("^%s*(%S*)%s*(%S*)")
    cmd = (cmd or ""):lower()
    arg = (arg or ""):lower()

    if cmd == "" or cmd == "options" or cmd == "settings" then
        SettingsMod:Open()
        return
    end

    if cmd == "hub" then
        if ns.PartyHub then
            ns.PartyHub:Toggle()
        end
        return
    end

    if cmd == "chains" or cmd == "chain" then
        if ns.PartyHub then
            ns.PartyHub.activeTab = 3
            ns.PartyHub.selectedRow = 1
            ns.PartyHub:Show()
        end
        return
    end

    if cmd == "sync" then
        ns.ManualSync:ActionForRole()
        return
    end

    if cmd == "plan" or cmd == "guide" then
        ns.ManualSync:PushPlan(false)
        return
    end

    if cmd == "waypoint" or cmd == "wp" then
        ns.ManualSync:PushWaypoint(false)
        return
    end

    if cmd == "request" or cmd == "req" then
        ns.ManualSync:RequestSync(false)
        return
    end

    if cmd == "shareall" then
        if ns.QuestDiff then
            ns.QuestDiff:ShareAllPushable()
        end
        return
    end

    if cmd == "menu" then
        if ns.Minimap and type(ns.Minimap.OpenMenu) == "function" then
            ns.Minimap:OpenMenu(UIParent)
        end
        return
    end

    if cmd == "debug" then
        if ns.db then
            ns.db.debug = not ns.db.debug
            ns.Log:Info(ns.db.debug and L.CHAT_DEBUG_ON or L.CHAT_DEBUG_OFF, false)
        end
        return
    end

    if cmd == "test" then
        if arg == "capture" then
            ns.ManualSync:TestCapture()
        elseif arg == "replay" then
            ns.ManualSync:TestReplay()
        else
            ns.ManualSync:TestFull()
        end
        return
    end

    if cmd == "status" then
        local roleKey = ns.Party:GetRoleKey()
        local roleText = (roleKey == "leader" and L.ROLE_LEADER) or (roleKey == "member" and L.ROLE_MEMBER) or L.ROLE_SOLO
        local enabledText = (ns.db and ns.db.enabled) and L.CHAT_STATUS_ON or L.CHAT_STATUS_OFF
        local debugText = (ns.db and ns.db.debug) and L.CHAT_STATUS_ON or L.CHAT_STATUS_OFF
        local presenceText = (ns.Presence and ns.Presence:GetSummary().label) or L.CHAT_NONE
        local lastText = (ns.ManualSync and ns.ManualSync.lastSummary) or L.CHAT_NONE
        ns.Log:Info(string.format(L.CHAT_STATUS, enabledText, roleText, presenceText, debugText, lastText), false)
        return
    end

    ns.Log:Info(L.CHAT_HELP, false)
end
