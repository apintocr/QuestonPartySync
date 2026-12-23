local _, ns = ...

-- Pure Lua wire protocol & chunk assembler (no WoW frame or API dependencies).
local Protocol = {}
ns.Protocol = Protocol

Protocol.PREFIX = "QuestonPS"
Protocol.MAX_MSG_BYTES = 255
Protocol.CHUNK_SIZE = 190
Protocol.QL_CHUNK_SIZE = 180
Protocol.DEFAULT_TTL = 20
Protocol.MAX_TITLE_BYTES = 110

function Protocol:SanitizeTitle(title, maxBytes)
    local limit = maxBytes or self.MAX_TITLE_BYTES
    if type(title) ~= "string" then
        return ""
    end
    local s = title:gsub("[\r\n\t|]", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if #s > limit then
        s = s:sub(1, limit)
        while #s > 0 do
            local b = s:byte(#s)
            if b < 128 or b >= 192 then
                if b >= 192 then
                    s = s:sub(1, #s - 1)
                end
                break
            end
            s = s:sub(1, #s - 1)
        end
    end
    return s
end

function Protocol:PackRequest()
    return "REQ:1"
end

function Protocol:PackHelloRequest()
    return "HREQ:1"
end

function Protocol:PackHello(version, planSig)
    local ver = self:SanitizeTitle(tostring(version or "3.1.0"), 24):gsub(":", ".")
    local sig = self:SanitizeTitle(tostring(planSig or ""), 64):gsub(":", "-")
    return string.format("H1:%s:%s", ver, sig)
end

function Protocol:PackAck(seq, status)
    local s = tonumber(seq)
    if not s or s < 0 then
        return nil, "invalid_seq"
    end
    local st = tostring(status or "ok"):gsub("[^%w_%-]", "")
    if st == "" then st = "ok" end
    return string.format("ACK1:%d:%s", math.floor(s), st), nil
end

function Protocol:PackQuestLogRequest()
    return "QLREQ:1"
end

function Protocol:PackQuestShareAsk(questID)
    local q = tonumber(questID)
    if not q or q < 1 then
        return nil, "invalid_quest_id"
    end
    return string.format("QASK1:%d", math.floor(q)), nil
end

local function PackCSVChunks(prefixTag, ids, maxBodyLen)
    if type(ids) ~= "table" or #ids == 0 then
        return { prefixTag .. ":1/1:" }, nil
    end
    local clean = {}
    for _, id in ipairs(ids) do
        local n = tonumber(id)
        if n and n >= 1 then
            clean[#clean + 1] = tostring(math.floor(n))
        end
    end
    if #clean == 0 then
        return { prefixTag .. ":1/1:" }, nil
    end

    local groups = {}
    local current = {}
    local currentLen = 0
    for _, s in ipairs(clean) do
        local addLen = #s + (#current > 0 and 1 or 0)
        if #current > 0 and (currentLen + addLen) > maxBodyLen then
            groups[#groups + 1] = table.concat(current, ",")
            current = { s }
            currentLen = #s
        else
            current[#current + 1] = s
            currentLen = currentLen + addLen
        end
    end
    if #current > 0 then
        groups[#groups + 1] = table.concat(current, ",")
    end

    local total = #groups
    local out = {}
    for idx = 1, total do
        local msg = string.format("%s:%d/%d:%s", prefixTag, idx, total, groups[idx])
        if #msg > Protocol.MAX_MSG_BYTES then
            return nil, "chunk_too_large"
        end
        out[idx] = msg
    end
    return out, nil
end

function Protocol:PackQuestLog(questIDs)
    return PackCSVChunks("QL1", questIDs, self.QL_CHUNK_SIZE)
end

function Protocol:PackChainQuery(questIDs)
    return PackCSVChunks("CQ1", questIDs, self.QL_CHUNK_SIZE)
end

function Protocol:PackChainReply(completedIDs)
    return PackCSVChunks("CR1", completedIDs, self.QL_CHUNK_SIZE)
end

function Protocol:PackWaypointQueue(stops)
    if type(stops) ~= "table" or #stops == 0 then
        return nil, "empty_stops"
    end
    local limit = math.min(#stops, 8)
    local out = {}
    for idx = 1, limit do
        local st = stops[idx]
        local q = math.max(0, math.floor(tonumber(st.questID) or 0))
        local m = math.max(0, math.floor(tonumber(st.mapID) or 0))
        local px = tonumber(st.x) or 0
        local py = tonumber(st.y) or 0
        if m <= 0 or px < 0 or px > 1 or py < 0 or py > 1 then
            return nil, "invalid_stop"
        end
        local clean = self:SanitizeTitle(st.title or "", self.MAX_TITLE_BYTES)
        local msg = string.format("WQ1:%d/%d:%d:%d:%.4f:%.4f:%s", idx, limit, q, m, px, py, clean)
        if #msg > self.MAX_MSG_BYTES then
            local overhead = #msg - #clean
            clean = self:SanitizeTitle(clean, math.max(0, self.MAX_MSG_BYTES - overhead))
            msg = string.format("WQ1:%d/%d:%d:%d:%.4f:%.4f:%s", idx, limit, q, m, px, py, clean)
        end
        out[idx] = msg
    end
    return out, nil
end

function Protocol:PackPlan(seq, encodedPlan)
    if type(seq) ~= "number" or seq < 1 or math.floor(seq) ~= seq then
        return nil, "invalid_seq"
    end
    if type(encodedPlan) ~= "string" or encodedPlan == "" then
        return nil, "empty_plan"
    end
    local chunkSize = self.CHUNK_SIZE
    local total = math.max(1, math.ceil(#encodedPlan / chunkSize))
    local chunks = {}
    for idx = 1, total do
        local startPos = ((idx - 1) * chunkSize) + 1
        local slice = encodedPlan:sub(startPos, startPos + chunkSize - 1)
        local msg = string.format("P1:%d:%d/%d:%s", seq, idx, total, slice)
        if #msg > self.MAX_MSG_BYTES then
            return nil, "chunk_too_large"
        end
        chunks[idx] = msg
    end
    return chunks, nil
end

function Protocol:PackWaypoint(questID, mapID, x, y, title)
    local q = tonumber(questID)
    local m = tonumber(mapID)
    local px = tonumber(x)
    local py = tonumber(y)
    if not q or not m or not px or not py then
        return nil, "invalid_numbers"
    end
    q = math.max(0, math.floor(q))
    m = math.max(0, math.floor(m))
    if px < 0 or px > 1 or py < 0 or py > 1 then
        return nil, "coords_out_of_range"
    end
    local clean = self:SanitizeTitle(title or "", self.MAX_TITLE_BYTES)
    local msg = string.format("W1:%d:%d:%.4f:%.4f:%s", q, m, px, py, clean)
    if #msg > self.MAX_MSG_BYTES then
        local overhead = #msg - #clean
        clean = self:SanitizeTitle(clean, math.max(0, self.MAX_MSG_BYTES - overhead))
        msg = string.format("W1:%d:%d:%.4f:%.4f:%s", q, m, px, py, clean)
    end
    return msg, nil
end

function Protocol:Parse(raw)
    if type(raw) ~= "string" or raw == "" then
        return nil, "empty"
    end

    local reqVer = raw:match("^REQ:(%d+)$")
    if reqVer then
        local ver = tonumber(reqVer)
        if not ver or ver < 1 then
            return nil, "bad_req_version"
        end
        return { kind = "REQ", version = math.floor(ver) }, nil
    end

    if raw == "HREQ:1" then
        return { kind = "HELLO_REQ" }, nil
    end

    if raw == "QLREQ:1" then
        return { kind = "QUEST_LOG_REQ" }, nil
    end

    local hVer, hSig = raw:match("^H1:([^:]+):(.*)$")
    if hVer then
        return { kind = "HELLO", version = hVer, planSig = hSig or "" }, nil
    end

    local ackSeq, ackStatus = raw:match("^ACK1:(%d+):([%w_%-]+)$")
    if ackSeq then
        return { kind = "ACK", seq = math.floor(tonumber(ackSeq) or 0), status = ackStatus }, nil
    end

    local askQ = raw:match("^QASK1:(%d+)$")
    if askQ then
        local q = tonumber(askQ)
        if not q or q < 1 then
            return nil, "bad_quest_ask"
        end
        return { kind = "QUEST_ASK", questID = math.floor(q) }, nil
    end

    local qlIdx, qlTotal, qlBody = raw:match("^QL1:(%d+)/(%d+):(.*)$")
    if qlIdx then
        local idx = tonumber(qlIdx)
        local total = tonumber(qlTotal)
        if not idx or not total or idx < 1 or total < 1 or idx > total then
            return nil, "bad_quest_log"
        end
        local ids = {}
        for idStr in (qlBody or ""):gmatch("(%d+)") do
            local n = tonumber(idStr)
            if n and n >= 1 then
                ids[#ids + 1] = math.floor(n)
            end
        end
        return {
            kind = "QUEST_LOG",
            index = math.floor(idx),
            total = math.floor(total),
            ids = ids,
        }, nil
    end

    local cqIdx, cqTotal, cqBody = raw:match("^CQ1:(%d+)/(%d+):(.*)$")
    if cqIdx then
        local idx = tonumber(cqIdx)
        local total = tonumber(cqTotal)
        if not idx or not total or idx < 1 or total < 1 or idx > total then
            return nil, "bad_chain_query"
        end
        local ids = {}
        for idStr in (cqBody or ""):gmatch("(%d+)") do
            local n = tonumber(idStr)
            if n and n >= 1 then
                ids[#ids + 1] = math.floor(n)
            end
        end
        return {
            kind = "CHAIN_QUERY",
            index = math.floor(idx),
            total = math.floor(total),
            ids = ids,
        }, nil
    end

    local crIdx, crTotal, crBody = raw:match("^CR1:(%d+)/(%d+):(.*)$")
    if crIdx then
        local idx = tonumber(crIdx)
        local total = tonumber(crTotal)
        if not idx or not total or idx < 1 or total < 1 or idx > total then
            return nil, "bad_chain_reply"
        end
        local ids = {}
        for idStr in (crBody or ""):gmatch("(%d+)") do
            local n = tonumber(idStr)
            if n and n >= 1 then
                ids[#ids + 1] = math.floor(n)
            end
        end
        return {
            kind = "CHAIN_REPLY",
            index = math.floor(idx),
            total = math.floor(total),
            ids = ids,
        }, nil
    end

    local wqIdx, wqTotal, wqQ, wqM, wqX, wqY, wqTitle = raw:match("^WQ1:(%d+)/(%d+):(%d+):(%d+):([%d%.]+):([%d%.]+):(.*)$")
    if wqIdx then
        local idx = tonumber(wqIdx)
        local total = tonumber(wqTotal)
        local q = tonumber(wqQ)
        local m = tonumber(wqM)
        local px = tonumber(wqX)
        local py = tonumber(wqY)
        if not idx or not total or not q or not m or not px or not py
            or idx < 1 or total < 1 or idx > total or q < 0 or m <= 0
            or px < 0 or px > 1 or py < 0 or py > 1 then
            return nil, "bad_waypoint_queue"
        end
        return {
            kind = "WAYPOINT_QUEUE",
            index = math.floor(idx),
            total = math.floor(total),
            stop = {
                questID = math.floor(q),
                mapID = math.floor(m),
                x = px,
                y = py,
                title = wqTitle or "",
            },
        }, nil
    end

    local seqStr, idxStr, totalStr, data = raw:match("^P1:(%d+):(%d+)/(%d+):(.*)$")
    if seqStr then
        local seq = tonumber(seqStr)
        local idx = tonumber(idxStr)
        local total = tonumber(totalStr)
        if not seq or not idx or not total or seq < 1 or idx < 1 or total < 1 or idx > total or data == "" then
            return nil, "bad_plan_chunk"
        end
        return {
            kind = "PLAN_CHUNK",
            seq = math.floor(seq),
            index = math.floor(idx),
            total = math.floor(total),
            data = data,
        }, nil
    end

    local qStr, mStr, xStr, yStr, title = raw:match("^W1:(%d+):(%d+):([%d%.]+):([%d%.]+):(.*)$")
    if qStr then
        local q = tonumber(qStr)
        local m = tonumber(mStr)
        local px = tonumber(xStr)
        local py = tonumber(yStr)
        if not q or not m or not px or not py or q < 0 or m < 0 or px < 0 or px > 1 or py < 0 or py > 1 then
            return nil, "bad_waypoint"
        end
        return {
            kind = "WAYPOINT",
            questID = math.floor(q),
            mapID = math.floor(m),
            x = px,
            y = py,
            title = title or "",
        }, nil
    end

    return nil, "unknown_packet"
end

function Protocol:NewAssembler(ttlSeconds)
    local ttl = tonumber(ttlSeconds) or self.DEFAULT_TTL
    local pending = {}

    local function Prune(now)
        if type(now) ~= "number" then
            return
        end
        for key, entry in pairs(pending) do
            if (now - entry.startedAt) > ttl then
                pending[key] = nil
            end
        end
    end

    local assembler = {}

    function assembler:Clear(senderKey)
        if senderKey then
            pending[senderKey] = nil
        else
            for k in pairs(pending) do
                pending[k] = nil
            end
        end
    end

    function assembler:Push(senderKey, pkt, now)
        if type(senderKey) ~= "string" or senderKey == "" then
            return nil, "invalid_sender"
        end
        if type(pkt) ~= "table" or pkt.kind ~= "PLAN_CHUNK" then
            return nil, "invalid_chunk"
        end

        local stamp = type(now) == "number" and now or 0
        Prune(stamp)

        local entry = pending[senderKey]
        if not entry or entry.seq ~= pkt.seq or entry.total ~= pkt.total then
            entry = {
                seq = pkt.seq,
                total = pkt.total,
                received = 0,
                startedAt = stamp,
                parts = {},
            }
            pending[senderKey] = entry
        end

        if entry.parts[pkt.index] == nil then
            entry.parts[pkt.index] = pkt.data
            entry.received = entry.received + 1
        end

        if entry.received < entry.total then
            return nil, nil
        end

        local assembled = {}
        for i = 1, entry.total do
            if type(entry.parts[i]) ~= "string" then
                return nil, "missing_chunk"
            end
            assembled[i] = entry.parts[i]
        end
        pending[senderKey] = nil
        return table.concat(assembled), nil
    end

    return assembler
end
