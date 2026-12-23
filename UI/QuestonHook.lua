local _, ns = ...

local QuestonHook = {}
ns.QuestonHook = QuestonHook

QuestonHook.button = nil
QuestonHook.dot = nil
QuestonHook.hooked = false
QuestonHook.barHideHooked = false

local function GetQueston()
    return ns.Queston and ns.Queston:Get() or nil
end

local function RoleInfo()
    local L = ns.L
    local roleKey = ns.Party and ns.Party:GetRoleKey() or "solo"
    if roleKey == "leader" then
        return roleKey, L.ROLE_LEADER, L.QBTN_SYNC, 0.18, 0.90, 0.62, L.QBTN_TIP_LEADER
    elseif roleKey == "member" then
        return roleKey, L.ROLE_MEMBER, L.QBTN_REQUEST, 0.35, 0.78, 1.00, L.QBTN_TIP_MEMBER
    end
    return "solo", L.ROLE_SOLO, L.QBTN_SOLO, 0.64, 0.67, 0.72, L.QBTN_TIP_SOLO
end

local function EnsureButton(parent)
    local btn = QuestonHook.button
    if not btn then
        local template = BackdropTemplateMixin and "BackdropTemplate" or nil
        btn = CreateFrame("Button", "QuestonPartySyncPlanButton", parent, template)
        btn:SetHeight(22)
        btn:SetFrameStrata("HIGH")
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        if ns.Theme then
            ns.Theme:ApplyCardBackdrop(btn, { 0.08, 0.09, 0.12, 0.90 }, ns.Theme.COLORS.BORDER)
        end

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetColorTexture(1, 0.82, 0.25, 0.16)

        local dot = ns.Theme and ns.Theme:CreateStatusDot(btn, 7) or nil
        if dot then
            dot:SetPoint("LEFT", btn, "LEFT", 7, 0)
            QuestonHook.dot = dot
        end

        local label = btn:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        if dot then
            label:SetPoint("LEFT", dot, "RIGHT", 5, 0)
        else
            label:SetPoint("CENTER", btn, "CENTER", 0, 0)
        end
        btn.label = label

        btn:SetScript("OnClick", function(selfBtn, mouseButton)
            if mouseButton == "RightButton" then
                if ns.Minimap and type(ns.Minimap.OpenMenu) == "function" then
                    ns.Minimap:OpenMenu(selfBtn)
                end
                return
            end
            if IsShiftKeyDown and IsShiftKeyDown() and ns.PartyHub then
                ns.PartyHub:Toggle()
                return
            end
            if ns.ManualSync then
                ns.ManualSync:ActionForRole()
            end
        end)

        btn:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip then
                return
            end
            local L = ns.L
            local _, roleName, _, r, g, b, tipLine = RoleInfo()
            GameTooltip:SetOwner(selfBtn, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine(L.ADDON_TITLE, 1, 0.82, 0)
            local presence = ns.Presence and ns.Presence:GetSummary() or nil
            if presence and presence.totalParty > 0 then
                GameTooltip:AddLine(string.format("%s · %s", roleName, presence.label), r, g, b)
            else
                GameTooltip:AddLine(string.format(L.MENU_ROLE, roleName), r, g, b)
            end
            GameTooltip:AddLine(tipLine, 1, 1, 1, true)
            if ns.CombatQueue and ns.CombatQueue:HasPending() then
                GameTooltip:AddLine(string.format(L.TIP_COMBAT_QUEUED, ns.CombatQueue:PendingSummary()), 1, 0.72, 0.2, true)
            end
            if ns.ManualSync and ns.ManualSync.lastSummary then
                GameTooltip:AddLine(string.format(L.TIP_LAST_SYNC, ns.ManualSync.lastSummary), 0.85, 0.85, 0.85, true)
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

        QuestonHook.button = btn
    end

    if btn:GetParent() ~= parent then
        btn:SetParent(parent)
    end
    return btn
end

local function FindRightmostTabEdge(bandContent, selfBtn)
    local maxRight = 0
    if not bandContent or type(bandContent.GetChildren) ~= "function" then
        return maxRight
    end
    local bandLeft = type(bandContent.GetLeft) == "function" and tonumber(bandContent:GetLeft()) or nil
    if not bandLeft then
        return maxRight
    end
    for _, child in ipairs({ bandContent:GetChildren() }) do
        if child ~= selfBtn and type(child.IsShown) == "function" and child:IsShown() then
            local cLeft = type(child.GetLeft) == "function" and tonumber(child:GetLeft()) or nil
            local cRight = type(child.GetRight) == "function" and tonumber(child:GetRight()) or nil
            if cLeft and cRight then
                local relLeft = cLeft - bandLeft
                local relRight = cRight - bandLeft
                if relLeft >= -4 and relLeft < 260 and relRight > maxRight then
                    maxRight = relRight
                end
            end
        end
    end
    return maxRight
end

function QuestonHook:Refresh()
    local Q = GetQueston()
    local builder = Q and Q.PlanBuilder or nil
    local bar = builder and rawget(builder, "bar") or nil
    local soloHidden = ns.db and ns.db.hideUIWhenSolo == true and not (ns.Party and ns.Party:IsInParty())

    if not bar or not bar:IsShown() or soloHidden then
        if self.button then
            self.button:Hide()
        end
        return
    end

    local steps = Q and Q.GuideSteps or nil
    local rightBand = steps and steps.rightBand or nil
    local bandContent = rightBand and (rightBand.content or rightBand) or nil
    local useBand = bandContent ~= nil and type(rightBand.IsShown) == "function" and rightBand:IsShown()

    local host = useBand and bandContent or bar
    local btn = EnsureButton(host)

    local roleKey, _, text, r, g, b = RoleInfo()
    btn.label:SetText(text)
    btn.label:SetTextColor(r, g, b)

    if self.dot and ns.Theme then
        local dotState = nil
        if ns.CombatQueue and ns.CombatQueue:HasPending() then
            dotState = "amber"
        elseif roleKey == "leader" then
            dotState = "emerald"
        elseif roleKey == "member" then
            dotState = "azure"
        end
        ns.Theme:SetDotState(self.dot, dotState)
    end

    local textWidth = tonumber(btn.label:GetStringWidth()) or 70
    local dotPad = (self.dot and self.dot:IsShown()) and 14 or 4
    local btnWidth = math.max(94, math.ceil(textWidth + dotPad + 16))
    btn:SetWidth(btnWidth)

    btn:ClearAllPoints()
    if useBand then
        local tabEdge = FindRightmostTabEdge(bandContent, btn)
        local x = math.max(150, math.ceil(tabEdge + 16))
        local hostWidth = type(bandContent.GetWidth) == "function" and tonumber(bandContent:GetWidth()) or 600
        if x + btnWidth > hostWidth - 180 then
            x = math.max(150, hostWidth - 180 - btnWidth)
        end
        btn:SetPoint("TOPLEFT", bandContent, "TOPLEFT", x, -3)
    else
        btn:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -8, -1)
    end

    btn:SetFrameLevel((tonumber(host:GetFrameLevel()) or 1) + 5)
    btn:Show()
end

function QuestonHook:HookBuilder()
    if self.hooked then
        return
    end
    local Q = GetQueston()
    local builder = Q and Q.PlanBuilder or nil
    if not builder or type(builder.DrawBar) ~= "function" then
        return
    end

    self.hooked = true
    pcall(hooksecurefunc, builder, "DrawBar", function()
        local bar = rawget(builder, "bar")
        if bar and not QuestonHook.barHideHooked and type(bar.HookScript) == "function" then
            QuestonHook.barHideHooked = true
            pcall(bar.HookScript, bar, "OnHide", function()
                if QuestonHook.button then
                    QuestonHook.button:Hide()
                end
            end)
        end
        QuestonHook:Refresh()
    end)
end

function QuestonHook:Initialize()
    self:HookBuilder()

    if not self.eventFrame then
        local f = CreateFrame("Frame")
        self.eventFrame = f
        f:RegisterEvent("GROUP_ROSTER_UPDATE")
        f:RegisterEvent("PARTY_LEADER_CHANGED")
        f:SetScript("OnEvent", function()
            QuestonHook:Refresh()
        end)
    end
end
