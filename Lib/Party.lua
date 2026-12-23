local _, ns = ...

local Party = {}
ns.Party = Party

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function NormalizeCompare(s)
    if type(s) ~= "string" or s == "" then
        return nil
    end
    return Trim(s):gsub("%s+", "-"):lower()
end

function Party:GetChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    if IsInGroup and LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME) then
        if IsInRaid and IsInRaid() then
            return nil
        end
        return "PARTY"
    end
    if IsInGroup and IsInGroup() then
        if IsInRaid and IsInRaid() then
            return nil
        end
        return "PARTY"
    end
    return nil
end

function Party:IsInParty()
    return self:GetChannel() ~= nil
end

local function UnitIsLeader(unit)
    if not UnitIsGroupLeader then
        return false
    end
    if UnitIsGroupLeader(unit) == true then
        return true
    end
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        if UnitIsGroupLeader(unit, LE_PARTY_CATEGORY_INSTANCE) == true then
            return true
        end
    end
    if IsInGroup and LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME) then
        if UnitIsGroupLeader(unit, LE_PARTY_CATEGORY_HOME) == true then
            return true
        end
    end
    return false
end

function Party:IsLeader()
    if not self:IsInParty() then
        return false
    end
    return UnitIsLeader("player")
end

function Party:ShortName(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    local base = name:match("^%s*([^%-]+)") or name
    base = base:match("^%s*([^%s]+)") or base
    base = Trim(base)
    return base ~= "" and base or nil
end

function Party:NormalizeName(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    if name:find("-", 1, true) then
        return name
    end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or nil
    if type(realm) == "string" and realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

function Party:FullUnitName(unit)
    if UnitFullName then
        local first, second = UnitFullName(unit)
        if type(first) == "string" and first ~= "" then
            if type(second) == "string" and second ~= "" then
                return first .. "-" .. second
            end
            return self:NormalizeName(first)
        end
    end
    if UnitName then
        local name = UnitName(unit)
        if type(name) == "string" and name ~= "" then
            return self:NormalizeName(name)
        end
    end
    return nil
end

function Party:PlayerName()
    local name = UnitName and UnitName("player") or nil
    if type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

function Party:FullPlayerName()
    return self:FullUnitName("player")
end

function Party:IsSelf(sender)
    if type(sender) ~= "string" or sender == "" then
        return false
    end
    local fullMe = self:FullPlayerName()
    local normSender = NormalizeCompare(self:NormalizeName(sender))
    local normMe = NormalizeCompare(fullMe)
    if normSender and normMe and normSender == normMe then
        return true
    end
    local shortSender = self:ShortName(sender)
    local shortMe = self:ShortName(fullMe or self:PlayerName())
    return shortSender ~= nil and shortMe ~= nil and shortSender:lower() == shortMe:lower()
end

local function UnitNamesMatch(self, unit, sender)
    local normSender = NormalizeCompare(self:NormalizeName(sender))
    local shortSender = self:ShortName(sender)
    if not shortSender then
        return false
    end

    local unitFull = self:FullUnitName(unit)
    local normUnit = NormalizeCompare(unitFull)
    if normUnit and normSender and normUnit == normSender then
        return true
    end

    local unitShort = self:ShortName(unitFull or (UnitName and UnitName(unit)))
    if unitShort and unitShort:lower() == shortSender:lower() then
        return true
    end
    return false
end

function Party:IsSenderLeader(sender, allowSelf)
    if type(sender) ~= "string" or sender == "" then
        return false
    end
    if self:IsSelf(sender) then
        return allowSelf == true
    end
    local foundLeader = nil
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists and UnitExists(unit) and UnitIsLeader(unit) then
            foundLeader = self:FullUnitName(unit) or (UnitName and UnitName(unit)) or unit
            if UnitNamesMatch(self, unit, sender) then
                return true
            end
        end
    end
    if foundLeader and ns.Log then
        ns.Log:Debug("AUTH", string.format("Leader mismatch: sender=%s, partyLeader=%s", tostring(sender), tostring(foundLeader)))
    end
    return false
end

function Party:GetRoleKey()
    if self:IsLeader() then
        return "leader"
    end
    if self:IsInParty() then
        return "member"
    end
    return "solo"
end
