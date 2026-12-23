-- Pure Lua 5.1 unit tests for Lib/Protocol.lua (no WoW client required).

local ns = {}
local chunk = assert(loadfile("Lib/Protocol.lua"))
chunk("QuestonPartySync", ns)

local Protocol = assert(ns.Protocol, "ns.Protocol should be initialized")

local function assertEq(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
    end
end

local function assertTrue(cond, label)
    if not cond then
        error(label or "assertion failed", 2)
    end
end

-- 1. SanitizeTitle: strips pipes/control chars and respects UTF-8 boundaries.
do
    local clean = Protocol:SanitizeTitle("  Hello|World\t\r\n  ", 40)
    assertEq(clean, "Hello World", "SanitizeTitle control/pipe strip")

    -- "é" is 2 bytes (0xC3 0xA9); truncating at 3 bytes must not split it.
    local utf8Str = "ab\195\169cd"
    local clipped = Protocol:SanitizeTitle(utf8Str, 3)
    assertEq(clipped, "ab", "SanitizeTitle UTF-8 boundary")
end

-- 2. PackPlan + Parse + NewAssembler: single, multi-chunk, out-of-order, duplicate, seq reset, TTL.
do
    local payload = string.rep("Q1234567890|", 60) -- > 600 bytes -> 4 chunks
    local chunks, err = Protocol:PackPlan(7, payload)
    assertTrue(err == nil and type(chunks) == "table" and #chunks >= 3, "PackPlan multi-chunk")

    local parsedChunks = {}
    for i, msg in ipairs(chunks) do
        assertTrue(#msg <= Protocol.MAX_MSG_BYTES, "PackPlan <= 255 bytes #" .. i)
        local pkt, perr = Protocol:Parse(msg)
        assertTrue(perr == nil and pkt and pkt.kind == "PLAN_CHUNK", "Parse PLAN_CHUNK #" .. i)
        parsedChunks[i] = pkt
    end

    local asm = Protocol:NewAssembler(20)
    -- Feed out-of-order with a duplicate chunk.
    local out, aerr = asm:Push("Alice", parsedChunks[#parsedChunks], 100)
    assertTrue(out == nil and aerr == nil, "Assembler partial #1")
    out, aerr = asm:Push("Alice", parsedChunks[#parsedChunks], 101)
    assertTrue(out == nil and aerr == nil, "Assembler duplicate chunk")
    for i = 1, #parsedChunks - 1 do
        out, aerr = asm:Push("Alice", parsedChunks[i], 102)
        if i < #parsedChunks - 1 then
            assertTrue(out == nil and aerr == nil, "Assembler partial #" .. i)
        else
            assertEq(out, payload, "Assembler full reassembly")
            assertTrue(aerr == nil, "Assembler no error")
        end
    end

    -- Sequence replacement & TTL expiry.
    local oldChunks = Protocol:PackPlan(1, "OLD_DATA")
    local newChunks = Protocol:PackPlan(2, string.rep("N", 300))
    local pOld = Protocol:Parse(oldChunks[1])
    local pNew1 = Protocol:Parse(newChunks[1])
    local pNew2 = Protocol:Parse(newChunks[2])

    assertTrue(asm:Push("Bob", pNew1, 10) == nil, "Bob seq 2 part 1")
    -- Stale or different seq resets pending buffer.
    assertEq(asm:Push("Bob", pOld, 11), "OLD_DATA", "Bob seq 1 single chunk")

    assertTrue(asm:Push("Cara", pNew1, 10) == nil, "Cara part 1 at t=10")
    -- At t=40 (ttl=20 exceeded), part 1 was pruned so part 2 alone cannot complete.
    local caraOut = asm:Push("Cara", pNew2, 40)
    assertTrue(caraOut == nil, "Cara TTL expiry")
end

-- 3. PackWaypoint & PackWaypointQueue
do
    local longTitle = string.rep("Waypoint", 40)
    local msg, err = Protocol:PackWaypoint(421, 1415, 0.3456, 0.7891, longTitle)
    assertTrue(err == nil and type(msg) == "string", "PackWaypoint valid")
    assertTrue(#msg <= Protocol.MAX_MSG_BYTES, "PackWaypoint <= 255 bytes")

    local pkt, perr = Protocol:Parse(msg)
    assertTrue(perr == nil and pkt and pkt.kind == "WAYPOINT", "Parse WAYPOINT")
    assertEq(pkt.questID, 421, "WAYPOINT questID")
    assertEq(pkt.mapID, 1415, "WAYPOINT mapID")
    assertTrue(math.abs(pkt.x - 0.3456) < 0.0005, "WAYPOINT x")
    assertTrue(math.abs(pkt.y - 0.7891) < 0.0005, "WAYPOINT y")

    local _, badErr = Protocol:PackWaypoint(1, 1415, 1.5, 0.5, "Bad")
    assertEq(badErr, "coords_out_of_range", "PackWaypoint out-of-range")

    local stops = {}
    for i = 1, 10 do
        stops[i] = { questID = 100 + i, mapID = 1415, x = 0.1 * (i % 9), y = 0.2, title = "Stop " .. i }
    end
    local wq, wqErr = Protocol:PackWaypointQueue(stops)
    assertTrue(wqErr == nil and type(wq) == "table" and #wq == 8, "PackWaypointQueue caps at 8 stops")
    local wqPkt, wqPerr = Protocol:Parse(wq[1])
    assertTrue(wqPerr == nil and wqPkt.kind == "WAYPOINT_QUEUE", "Parse WAYPOINT_QUEUE")
    assertEq(wqPkt.total, 8, "WAYPOINT_QUEUE total")
    assertEq(wqPkt.stop.questID, 101, "WAYPOINT_QUEUE stop questID")
end

-- 4. PackQuestLog (QL1), PackChainQuery (CQ1), PackChainReply (CR1)
do
    local ids = {}
    for i = 1, 80 do
        ids[i] = 10000 + i
    end

    local function verifyCSV(packFn, expectedKind)
        local msgs, err = packFn(Protocol, ids)
        assertTrue(err == nil and type(msgs) == "table" and #msgs >= 2, expectedKind .. " multi-chunk")
        local seen = {}
        for _, m in ipairs(msgs) do
            assertTrue(#m <= Protocol.MAX_MSG_BYTES, expectedKind .. " <= 255 bytes")
            local p, perr = Protocol:Parse(m)
            assertTrue(perr == nil and p and p.kind == expectedKind, expectedKind .. " Parse")
            for _, id in ipairs(p.ids) do
                seen[#seen + 1] = id
            end
        end
        assertEq(#seen, #ids, expectedKind .. " total IDs preserved")
        assertEq(seen[1], 10001, expectedKind .. " first ID")
        assertEq(seen[#seen], 10080, expectedKind .. " last ID")
    end

    verifyCSV(Protocol.PackQuestLog, "QUEST_LOG")
    verifyCSV(Protocol.PackChainQuery, "CHAIN_QUERY")
    verifyCSV(Protocol.PackChainReply, "CHAIN_REPLY")
end

-- 5. Control packets: REQ, HREQ, H1, ACK1, QLREQ, QASK1
do
    assertEq(Protocol:Parse(Protocol:PackRequest()).kind, "REQ", "Parse REQ")
    assertEq(Protocol:Parse(Protocol:PackHelloRequest()).kind, "HELLO_REQ", "Parse HREQ")
    assertEq(Protocol:Parse(Protocol:PackQuestLogRequest()).kind, "QUEST_LOG_REQ", "Parse QLREQ")

    local hPkt = Protocol:Parse(Protocol:PackHello("3.1.0", "plan:sig"))
    assertEq(hPkt.kind, "HELLO", "Parse HELLO")
    assertEq(hPkt.version, "3.1.0", "HELLO version")

    local ackMsg = Protocol:PackAck(12, "combat")
    local ackPkt = Protocol:Parse(ackMsg)
    assertEq(ackPkt.kind, "ACK", "Parse ACK")
    assertEq(ackPkt.seq, 12, "ACK seq")
    assertEq(ackPkt.status, "combat", "ACK status")

    local askMsg = Protocol:PackQuestShareAsk(555)
    local askPkt = Protocol:Parse(askMsg)
    assertEq(askPkt.kind, "QUEST_ASK", "Parse QASK1")
    assertEq(askPkt.questID, 555, "QASK1 questID")
end

print("All Protocol tests passed.")
