-- Use the same in-place NPC operation as the mobile game's God Resurrection spells.
local revive = GameMain:GetMod("ACSCheatRevive")
local offered, offeredMap, busy = {}, nil, {}

local function currentMap()
    local world = CS.XiaWorld.World.Instance
    return world and world.map
end

local function status(n, map)
    if not n or not n.IsValid or n.map ~= map or not n.IsPlayerThing or not n.IsSmartRace
        or n.IsVistor or n.InTomb or n.IsZombie or n.IsPuppet then return end
    if not n.IsDeath and not n.IsLingering then return end
    if not n:CanResurrection() or n:HasSpecialFlag(g_emNpcSpecailFlag.FLAG_NOSOUL) then return end
    if n.IsCorpse then return "尸体" end
    if n.IsLingering then return "弥留" end
end

function revive:List()
    offered, offeredMap = {}, currentMap()
    local rows = {}
    if not offeredMap then return rows, "请先载入门派地图。" end
    local npcs = offeredMap.Things:GetNpcsLua(nil)
    for i=0,npcs.Count-1 do
        local n = npcs[i]
        local state = status(n, offeredMap)
        if state and not busy[n.ID] then
            rows[#rows+1] = {id=n.ID, name=n:GetName(), status=state}
            offered[n.ID] = n
        end
    end
    table.sort(rows,function(a,b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    return rows
end

function revive:Apply(id, expectedStatus)
    local n, map = offered[id], currentMap()
    if not n or busy[id] or not map or map ~= offeredMap
        or CS.XiaWorld.ThingMgr.Instance:FindThingByID(id) ~= n then
        return false, "目标已变化，请重新打开人物名单。"
    end
    offered[id] = nil
    local state = status(n,map)
    if not state or state ~= expectedStatus then return false, "人物状态已变化，请刷新名单。" end
    local name = n:GetName()
    busy[id] = true
    local ok = pcall(function() n:Resurrection() end)
    busy[id] = nil
    if n.IsValid and CS.XiaWorld.ThingMgr.Instance:FindThingByID(id)==n
        and not n.IsDeath and not n.IsCorpse and not n.IsLingering then
        if not ok then return true, name.."已恢复生存状态，后续原生效果未能确认。" end
        return true, name..(state=="尸体" and "已原地复活。" or "已脱离弥留。")
    end
    return false, "未能确认"..name.."已复活，请查看人物当前状态。"
end

function revive:OnLeave() offered,offeredMap,busy={},nil,{} end
function revive:OnLoad() self:OnLeave() end
