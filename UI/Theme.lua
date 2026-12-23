local _, ns = ...

-- Centralized "Emerald & Gold Co-op Compass" visual system.
local Theme = {}
ns.Theme = Theme

Theme.MEDIA = {
    icon = "Interface\\AddOns\\QuestonPartySync\\Media\\Icon.tga",
    badgeShare = "Interface\\AddOns\\QuestonPartySync\\Media\\BadgeShare.tga",
    badgeWait = "Interface\\AddOns\\QuestonPartySync\\Media\\BadgeWait.tga",
}

Theme.COLORS = {
    EMERALD  = { 0.18, 0.90, 0.62 },
    GOLD     = { 1.00, 0.82, 0.25 },
    AZURE    = { 0.35, 0.78, 1.00 },
    AMBER    = { 1.00, 0.68, 0.20 },
    CRIMSON  = { 1.00, 0.35, 0.35 },
    WHITE    = { 0.95, 0.95, 0.95 },
    MUTED    = { 0.64, 0.67, 0.72 },
    OBSIDIAN = { 0.06, 0.07, 0.10, 0.92 },
    CARD_BG  = { 0.09, 0.11, 0.15, 0.85 },
    ROW_ALT  = { 0.11, 0.13, 0.18, 0.65 },
    ROW_SEL  = { 0.18, 0.32, 0.26, 0.75 },
    BORDER   = { 0.78, 0.64, 0.32, 0.70 },
}

function Theme:ApplyCardBackdrop(frame, bgColor, borderColor)
    if not frame or type(frame.SetBackdrop) ~= "function" then
        return
    end
    local bg = bgColor or self.COLORS.CARD_BG
    local bd = borderColor or self.COLORS.BORDER
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 0.9)
    frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4] or 0.7)
end

function Theme:CreatePillButton(parent, text, width, height)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = CreateFrame("Button", nil, parent, template)
    btn:SetSize(width or 96, height or 22)
    btn:RegisterForClicks("LeftButtonUp")
    self:ApplyCardBackdrop(btn, { 0.09, 0.11, 0.15, 0.92 }, self.COLORS.BORDER)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(1, 0.82, 0.25, 0.16)

    local label = btn:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    label:SetText(text or "")
    btn.label = label
    return btn
end

function Theme:CreateStatusDot(parent, size)
    local dot = parent:CreateTexture(nil, "OVERLAY")
    dot:SetSize(size or 7, size or 7)
    dot:SetTexture("Interface\\COMMON\\Indicator-Green")
    return dot
end

function Theme:SetDotState(dot, state)
    if not dot then
        return
    end
    if state == "synced" or state == "emerald" then
        dot:SetTexture("Interface\\COMMON\\Indicator-Green")
        dot:SetVertexColor(0.20, 0.95, 0.62, 1)
        dot:Show()
    elseif state == "combat" or state == "amber" or state == "warn" then
        dot:SetTexture("Interface\\COMMON\\Indicator-Yellow")
        dot:SetVertexColor(1.00, 0.72, 0.20, 1)
        dot:Show()
    elseif state == "err" or state == "crimson" then
        dot:SetTexture("Interface\\COMMON\\Indicator-Red")
        dot:SetVertexColor(1.00, 0.35, 0.35, 1)
        dot:Show()
    elseif state == "azure" then
        dot:SetTexture("Interface\\COMMON\\Indicator-Green")
        dot:SetVertexColor(0.35, 0.78, 1.00, 1)
        dot:Show()
    else
        dot:Hide()
    end
end
