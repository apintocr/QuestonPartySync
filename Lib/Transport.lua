local _, ns = ...

local Transport = {}
ns.Transport = Transport

Transport.STAGGER_SECONDS = 0.05

local RESULT_NAMES = {
    [0] = "ok",
    [1] = "invalid_prefix",
    [2] = "invalid_message",
    [3] = "addon_throttle",
    [4] = "invalid_chat_type",
    [5] = "not_in_group",
    [6] = "target_required",
    [7] = "invalid_channel",
    [8] = "channel_throttle",
    [9] = "general_error",
    [10] = "not_in_guild",
    [11] = "lockdown",
    [12] = "target_offline",
}

function Transport:Register(prefix)
    if not (C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function") then
        return false, "no_chat_info"
    end
    local ok, res = pcall(C_ChatInfo.RegisterAddonMessagePrefix, prefix)
    if not ok then
        return false, tostring(res)
    end
    return true, res
end

function Transport:Send(prefix, message, channel, target)
    if not (C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function") then
        return false, "no_chat_info"
    end
    if type(message) ~= "string" or message == "" or #message > 255 then
        return false, "invalid_message_length"
    end
    if type(channel) ~= "string" or channel == "" then
        return false, "invalid_channel"
    end

    ns.Log:Debug("TX", string.format("%s (%s): %s", channel, tostring(target or "-"), message))

    local ok, res = pcall(C_ChatInfo.SendAddonMessage, prefix, message, channel, target)
    if not ok then
        return false, tostring(res)
    end
    if type(res) == "number" and res ~= 0 then
        local errName = RESULT_NAMES[res] or ("err_" .. tostring(res))
        ns.Log:Debug("TX-ERR", string.format("%s (%s) -> %s (%d)", channel, tostring(target or "-"), errName, res))
        return false, errName
    end
    return true, res
end

function Transport:SendBatch(prefix, messages, channel, target)
    if type(messages) ~= "table" or #messages == 0 then
        return false, "empty_batch"
    end
    if #messages <= 4 or not (C_Timer and type(C_Timer.After) == "function") then
        for i = 1, #messages do
            local ok, err = self:Send(prefix, messages[i], channel, target)
            if not ok then
                return false, err
            end
        end
        return true, #messages
    end

    for i = 1, #messages do
        local msg = messages[i]
        local delay = (i - 1) * self.STAGGER_SECONDS
        if delay == 0 then
            local ok, err = self:Send(prefix, msg, channel, target)
            if not ok then
                return false, err
            end
        else
            C_Timer.After(delay, function()
                Transport:Send(prefix, msg, channel, target)
            end)
        end
    end
    return true, #messages
end

function Transport:SendLoopback(prefix, messages, localDeliverFn)
    local list = type(messages) == "string" and { messages } or messages
    if type(list) ~= "table" or #list == 0 then
        return false, "empty_batch"
    end

    local full = ns.Party and ns.Party:FullPlayerName() or nil
    local bare = ns.Party and ns.Party:PlayerName() or nil
    local target = full or bare
    local ok, err = false, "no_player_name"

    if target then
        ok, err = self:Send(prefix, list[1], "WHISPER", target)
        if not ok and bare and bare ~= target then
            target = bare
            ok, err = self:Send(prefix, list[1], "WHISPER", target)
        end
    end

    if ok then
        if #list > 1 then
            local rest = {}
            for i = 2, #list do
                rest[#rest + 1] = list[i]
            end
            return self:SendBatch(prefix, rest, "WHISPER", target)
        end
        return true, 1
    end

    if type(localDeliverFn) == "function" then
        ns.Log:Debug("TX-LOOP", "WHISPER rejected (" .. tostring(err) .. "), using local async loopback")
        for i = 1, #list do
            local msg = list[i]
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.05 * i, function()
                    localDeliverFn(msg)
                end)
            else
                localDeliverFn(msg)
            end
        end
        return true, #list
    end

    return false, err
end
