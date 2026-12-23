local _, ns = ...

local MinimapMod = {}
ns.Minimap = MinimapMod

MinimapMod.button = nil
MinimapMod.statusDot = nil
MinimapMod.compartmentRegistered = false

local function RoleLabel()
    local L = ns.L
    local key = ns.Party and ns.Party:GetRoleKey() or "solo"
    if key == "leader" then
        return L.ROLE_LEADER, "leader"
    elseif key == "member" then
        return L.ROLE_MEMBER, "member"
    end
    return L.ROLE_SOLO, "solo"
end

function MinimapMod:OpenMenu(anchorFrame)
    local L = ns.L
    if MenuUtil and type(MenuUtil.CreateContextMenu) == "function" then
        MenuUtil.CreateContextMenu(anchorFrame or UIParent, function(_, rootDescription)
            local roleName, roleKey = RoleLabel()
            rootDescription:CreateTitle(L.ADDON_TITLE)
            rootDescription:CreateTitle(string.format(L.MENU_ROLE, roleName))
            rootDescription:CreateDivider()

            rootDescription:CreateButton(L.MENU_OPEN_HUB, function()
                if ns.PartyHub then ns.PartyHub:Toggle() end
            end)

            if roleKey == "leader" then
                rootDescription:CreateButton(L.MENU_SYNC_ALL, function()
                    ns.ManualSync:PushAll(false)
                end)
                rootDescription:CreateButton(L.MENU_SYNC_PLAN, function()
                    ns.ManualSync:PushPlan(false)
                end)
                rootDescription:CreateButton(L.MENU_SYNC_WAYPOINT, function()
                    ns.ManualSync:PushWaypoint(false)
                end)
            elseif roleKey == "member" then
                rootDescription:CreateButton(L.MENU_REQUEST, function()
                    ns.ManualSync:RequestSync(false)
                end)
            end

            if roleKey ~= "solo" then
                rootDescription:CreateButton(L.MENU_SHARE_ALL, function()
                    if ns.QuestDiff then ns.QuestDiff:ShareAllPushable() end
                end)
            end

            rootDescription:CreateDivider()
            rootDescription:CreateCheckbox(L.MENU_DEBUG, function()
                return ns.db and ns.db.debug == true
            end, function()
                if ns.db then
                    ns.db.debug = not ns.db.debug
                    ns.Log:Info(ns.db.debug and L.CHAT_DEBUG_ON or L.CHAT_DEBUG_OFF, false)
                end
            end)
            rootDescription:CreateCheckbox(L.OPT_ENABLED, function()
                return ns.db and ns.db.enabled == true
            end, function()
                if ns.db then
                    ns.db.enabled = not ns.db.enabled
                    if ns.Lifecycle then ns.Lifecycle:Evaluate("setting_enabled") end
                    ns.Log:Info(ns.db.enabled and L.CHAT_ENABLED_MSG or L.CHAT_DISABLED_MSG, false)
                end
            end)
            rootDescription:CreateButton(L.MENU_OPEN_SETTINGS, function()
                if ns.Settings then
                    ns.Settings:Open()
                end
            end)
        end)
        return
    end

    ns.Log:Warn(L.MENU_UNAVAILABLE)
    ns.Log:Info(L.CHAT_HELP, false)
end

function MinimapMod:ApplyPosition()
    local btn = self.button
    local minimap = _G.Minimap
    if not btn or not minimap then
        return
    end
    local angle = (ns.db and type(ns.db.minimapAngle) == "number") and ns.db.minimapAngle or 205
    local rad = math.rad(angle)
    local rx = ((minimap:GetWidth() or 140) / 2) + 4
    local ry = ((minimap:GetHeight() or 140) / 2) + 4
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", minimap, "CENTER", math.cos(rad) * rx, math.sin(rad) * ry)
end

function MinimapMod:UpdateVisibility()
    if not self.button then
        return
    end
    local showOpt = not ns.db or ns.db.showMinimapButton ~= false
    local soloHidden = ns.db and ns.db.hideUIWhenSolo == true and not (ns.Party and ns.Party:IsInParty())
    if showOpt and not soloHidden then
        self.button:Show()
    else
        self.button:Hide()
    end

    if self.statusDot and ns.Theme then
        local state = nil
        if ns.CombatQueue and ns.CombatQueue:HasPending() then
            state = "amber"
        elseif ns.Party and ns.Party:IsInParty() then
            state = "emerald"
        end
        ns.Theme:SetDotState(self.statusDot, state)
    end
end

function MinimapMod:SetShown(shown)
    if ns.db then
        ns.db.showMinimapButton = shown == true
    end
    self:UpdateVisibility()
end

function MinimapMod:RegisterCompartment()
    if self.compartmentRegistered then
        return
    end
    local compartment = _G.AddonCompartmentFrame
    if type(compartment) == "table" and type(compartment.RegisterAddon) == "function" then
        local ok = pcall(compartment.RegisterAddon, compartment, {
            text = ns.L.ADDON_TITLE,
            icon = ns.Theme.MEDIA.icon,
            notCheckable = true,
            func = function(button, menuInputData)
                if type(menuInputData) == "table" and menuInputData.buttonName == "RightButton" then
                    MinimapMod:OpenMenu(button or UIParent)
                elseif ns.PartyHub then
                    ns.PartyHub:Toggle()
                end
            end,
        })
        if ok then
            self.compartmentRegistered = true
        end
    end
end

function MinimapMod:Initialize()
    self:RegisterCompartment()

    if self.button or not _G.Minimap then
        return
    end

    local btn = CreateFrame("Button", "QuestonPartySyncMinimapButton", _G.Minimap)
    self.button = btn
    btn:SetSize(32, 32)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    local icon = btn:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetTexture(ns.Theme.MEDIA.icon)
    if type(btn.CreateMaskTexture) == "function" then
        local mask = btn:CreateMaskTexture()
        mask:SetAllPoints(icon)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        icon:AddMaskTexture(mask)
    end

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local dot = ns.Theme:CreateStatusDot(btn, 8)
    dot:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
    self.statusDot = dot

    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    btn:SetScript("OnClick", function(selfBtn, mouseButton)
        if mouseButton == "RightButton" then
            MinimapMod:OpenMenu(selfBtn)
        elseif IsShiftKeyDown and IsShiftKeyDown() and ns.PartyHub then
            ns.PartyHub:Toggle()
        else
            ns.ManualSync:ActionForRole()
        end
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then
            return
        end
        local L = ns.L
        local roleName, roleKey = RoleLabel()
        GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
        GameTooltip:AddLine(L.ADDON_TITLE, 1, 0.82, 0)
        local presence = ns.Presence and ns.Presence:GetSummary() or nil
        if presence and presence.totalParty > 0 then
            GameTooltip:AddLine(string.format("%s · %s", roleName, presence.label), 0.18, 0.90, 0.62)
        else
            GameTooltip:AddLine(string.format(L.MENU_ROLE, roleName), 0.75, 0.9, 1)
        end
        if roleKey == "leader" then
            GameTooltip:AddLine(L.TIP_LEADER, 0.2, 1, 0.5, true)
        elseif roleKey == "member" then
            GameTooltip:AddLine(L.TIP_MEMBER, 0.2, 1, 0.5, true)
        else
            GameTooltip:AddLine(L.TIP_SOLO, 0.8, 0.8, 0.8, true)
        end
        if ns.CombatQueue and ns.CombatQueue:HasPending() then
            GameTooltip:AddLine(string.format(L.TIP_COMBAT_QUEUED, ns.CombatQueue:PendingSummary()), 1, 0.72, 0.2, true)
        end
        if ns.ManualSync and ns.ManualSync.lastSummary then
            GameTooltip:AddLine(string.format(L.TIP_LAST_SYNC, ns.ManualSync.lastSummary), 1, 1, 1, true)
        end
        GameTooltip:AddLine(L.TIP_SHIFT_HUB, 0.45, 0.80, 1.0, true)
        GameTooltip:AddLine(L.TIP_RIGHT_CLICK, 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    btn:SetScript("OnDragStart", function(selfBtn)
        selfBtn:SetScript("OnUpdate", function()
            local minimap = _G.Minimap
            if not minimap or not GetCursorPosition then
                return
            end
            local cx, cy = minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = minimap:GetEffectiveScale() or 1
            if not cx or not cy or not px or not py then
                return
            end
            px, py = px / scale, py / scale
            local angle = math.deg(math.atan2(py - cy, px - cx)) % 360
            if ns.db then
                ns.db.minimapAngle = angle
            end
            MinimapMod:ApplyPosition()
        end)
    end)

    btn:SetScript("OnDragStop", function(selfBtn)
        selfBtn:SetScript("OnUpdate", nil)
    end)

    self:ApplyPosition()
    self:UpdateVisibility()
end
