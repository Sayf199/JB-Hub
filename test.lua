local TAG = "[BoostDiag] "
local PROBE = 0.01
local WATCH = 1.5

local function readNumber(addr)
    local okT, tag = pcall(memory_read, "int", addr + 12)
    if not okT or tag ~= 3 then return nil end
    local okD, d = pcall(memory_read, "double", addr)
    if okD and type(d) == "number" and d == d then return d end
    return nil
end

local function keyPtr(node)
    local ok, kp = pcall(memory_read, "uintptr", node + 0x10)
    if ok and type(kp) == "number" and kp > 4096 then return kp end
    return nil
end

local function keyName(kp, off)
    local ok, s = pcall(memory_read, "string", kp + off)
    return ok and s or nil
end

local function strOffset(node)
    local kp = keyPtr(node)
    if not kp then return nil end
    for off = 0x10, 0x40, 4 do
        if keyName(kp, off) == "TrueEngineSpeed" then return off end
    end
    return nil
end

local function findGes(tes, off)
    for d = 1, 128 do
        for _, s in ipairs({ -d, d }) do
            local node = tes + s * 32
            local kp = keyPtr(node)
            if kp and keyName(kp, off) == "GarageEngineSpeed" and readNumber(node) then return node, s end
        end
    end
    return nil
end

local frames, fStart = 0, os.clock()
while os.clock() - fStart < 1 do task.wait() frames = frames + 1 end
local char = game:GetService("Players").LocalPlayer.Character
local hum = char and char:FindFirstChildOfClass("Humanoid")
local okS, seat = pcall(function() return hum.SeatPart end)
print(TAG .. string.format("fps ~%d | seat %s", frames, okS and seat and seat.Name or "none"))

local t0 = os.clock()
local ok, list = pcall(getgc, { "TrueEngineSpeed" })
list = ok and type(list) == "table" and list or {}
print(TAG .. string.format("getgc entries %d in %dms", #list, math.floor((os.clock() - t0) * 1000)))

local cands = {}
for i, e in ipairs(list) do
    local tes = tonumber(e.addr)
    local v = tes and readNumber(tes)
    local off = v and strOffset(tes)
    local ges, slot = nil, nil
    if off then ges, slot = findGes(tes, off) end
    local gv = ges and readNumber(ges)
    print(TAG .. string.format("#%d key %s | true %s | strOff %s | garage %s (slot %s)", i, tostring(e.key), tostring(v), off and string.format("0x%X", off) or "nil", tostring(gv), tostring(slot)))
    if ges and gv then cands[#cands + 1] = { i = i, tes = tes, ges = ges, t0 = v, orig = gv, kp = keyPtr(ges) } end
end

for _, c in ipairs(cands) do
    pcall(memory_write, "double", c.ges, c.orig + PROBE)
    local start = os.clock()
    local at, delta = nil, nil
    repeat
        task.wait()
        local t1 = readNumber(c.tes)
        if t1 and math.abs(t1 - c.t0) > 1e-9 then
            at, delta = os.clock() - start, t1 - c.t0
        end
    until at or os.clock() - start > WATCH
    local cur = readNumber(c.ges)
    if cur and keyPtr(c.ges) == c.kp and math.abs(cur - (c.orig + PROBE)) < 1e-6 then
        pcall(memory_write, "double", c.ges, c.orig)
    end
    if at then
        print(TAG .. string.format("#%d probe: true changed by %.5f after %dms (ratio %.2f)", c.i, delta, math.floor(at * 1000), delta / PROBE))
    else
        print(TAG .. string.format("#%d probe: true did not change in %.1fs", c.i, WATCH))
    end
end
print(TAG .. "done, candidates " .. #cands)
