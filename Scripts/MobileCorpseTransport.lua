local transport = GameMain:GetMod("ACSCorpseTransport")
local reserved = {"MoveNpc", "Hunting", "Slaughter", "SlaughterBoss", "BuryMe", "Seach", "MoveToBed"}

local function number(value)
    if type(value) == "number" then return value end
    if value ~= nil then return Lib.ToNumber(value) end
end

local function held(npc)
    return npc:HasSpecialFlag(CS.XiaWorld.g_emNpcSpecailFlag.FLAG_BEPICK)
end

local function atCell(npc, key)
    return npc.AtG and not held(npc) and number(npc.Key) == key
end

function transport:Classify(map, npc)
    if not map or not npc or not npc.IsValid or npc.map ~= map or npc.Hide or not npc.AtG
        or npc.Actable==false or npc.InTomb or held(npc) then return end
    if npc.IsCorpse and npc.IsDeath then return "corpse" end
    if not npc.IsSmartRace or npc.IsPlayerThing or npc.CanDoActionNoMagic then return end
    local camp = g_emFightCamp
    if npc.OCamp == camp.Player or (npc.Camp ~= camp.Enemy
        and not (npc.Camp == camp.None and npc.OCamp == camp.Enemy)) then return end
    if npc.IsLingering then return "dying" end
    local state = npc.HealthState
    if not npc.IsDeath and (state == g_emNpcHealthState.Coma or state == g_emNpcHealthState.Downed) then
        return "unconscious"
    end
end

local function command(npc)
    return npc:CheckCommandSingle("MoveNpc", true)
end

-- MoveNpc is a public Carry order. The native job locks and carries this
-- exact NPC, walks to the exact cell (OnPos), and puts it down on interruption.
function transport:TryAssign(map, npc, key, kind)
    key = number(key)
    if self:Classify(map,npc) ~= (kind or "corpse") then return false, "目标状态已改变。" end
    local destination, why = GameMain:GetMod("ACSCorpseDestination"):Resolve(map,key,npc)
    if destination == nil then return false, why end
    if atCell(npc, destination) then return false, "目标已经在指定地点。" end
    if (npc.CMDLock and npc.CMDLock.IsLocked) or (npc.Lock and npc.Lock.IsLocked) then
        return false, "目标已被其他工作占用。"
    end
    for _,name in ipairs(reserved) do
        if npc:CheckCommandSingle(name, true) then return false, "目标已有待办工作。" end
    end
    local care = GameMain:GetMod("ACSCorpseCare",true)
    if care and care.IsNurtureTarget and care:IsNurtureTarget(map,npc) then return false, "遗体已安排蕴养。" end
    -- The native initializer unboxes object[0] as System.Int32. A plain Lua
    -- number is boxed as a different numeric type on some mobile runtimes.
    local ok = pcall(function() npc:AddCommand("MoveNpc", CS.XLua.Cast.Int32(destination)) end)
    local cmd = command(npc)
    if cmd and number(cmd.GridKey) == destination and number(cmd.ID) then
        return true, number(cmd.ID)
    end
    return false, ok and "游戏未登记指定地点的搬运任务。" or "当前版本未能登记原生搬运任务。"
end

function transport:Status(map, npc, key, id)
    if not npc or not npc.IsValid or npc.map ~= map then return "gone" end
    if held(npc) then return "carrying" end
    if atCell(npc, number(key)) then return "arrived" end
    local cmd = command(npc)
    if not cmd or number(cmd.ID) ~= number(id) or number(cmd.GridKey) ~= number(key) then
        return "released"
    end
    return (cmd.IsLocked or cmd.OnlyWorkOn) and "carrying" or "queued"
end

function transport:CancelQueued(map, npc, key, id)
    local status = self:Status(map,npc,key,id)
    if status == "carrying" then return false end
    if status ~= "queued" then return true end
    pcall(npc.RemoveCommand,npc,"MoveNpc")
    return self:Status(map,npc,key,id) ~= "queued"
end
