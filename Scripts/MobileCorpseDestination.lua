local destination = GameMain:GetMod("ACSCorpseDestination")
local spillRadius = 2

local function cell(value)
    local kind = type(value)
    if kind == "userdata" or kind == "table" then
        local ok, n = pcall(Lib.ToNumber, value)
        value = ok and n
    end
    if type(value) == "number" and value >= 0 and value <= 2147483647 and value == math.floor(value) then
        return value
    end
end

local function currentMap(map)
    local world = CS.XiaWorld.World.Instance
    return world and map and map == world.map
end

function destination:Check(map, key)
    if not currentMap(map) then return false, "请先进入门派地图。" end
    key = cell(key)
    if not key or not map:KeyVaild(key) then return false, "请选择地图内的一格地面。" end
    if map:IsInDark(key, true) then return false, "请先揭开目的地的迷雾。" end
    if not map:CheckGridWalkAble(key, false) then return false, "该格无法行走，请选择可通行的地面。" end
    local terrain = map.Terrain:GetTerrain(key)
    if not terrain or terrain.IsWater then return false, "请选择陆地作为尸体搬运地点。" end
    if map.Things:GetThingAtGrid(key, CS.XiaWorld.g_emThingType.Building) then
        return false, "该格上有建筑，请选择一格空地。"
    end
    return true
end

function destination:Free(map, key)
    if not self:Check(map, key) then return false end
    local types = CS.XiaWorld.g_emThingType
    local things = map.Things
    return not things:GetThingAtGrid(key, g_emThingType.Npc)
        and (not types.Item or not things:GetThingAtGrid(key, types.Item))
        and (not types.Plant or not things:GetThingAtGrid(key, types.Plant))
end

function destination:Adjacent(map, first, second)
    first, second = cell(first), cell(second)
    if not first or not second or not map:KeyVaild(first) or not map:KeyVaild(second) then return false end
    local a, b = GridMgr:Key2P(first), GridMgr:Key2P(second)
    return math.abs(Lib.ToNumber(a[0])-Lib.ToNumber(b[0])) <= 1
        and math.abs(Lib.ToNumber(a[1])-Lib.ToNumber(b[1])) <= 1
end

function destination:AvailableCells(map, anchor, zone, first)
    if not map:KeyVaild(anchor) then return {} end
    local areas = CS.XiaWorld.AreaMgr.Instance
    local region = zone and areas:CheckArea(anchor, zone)
    if zone and not region then return {} end
    local origin = GridMgr:Key2P(anchor)
    local x, y = Lib.ToNumber(origin[0]), Lib.ToNumber(origin[1])
    local cells, seen = {}, {}
    local function add(key)
        key = cell(key)
        if key and not seen[key] and self:Free(map, key) then
            seen[key] = true
            local point = GridMgr:Key2P(key)
            local dx, dy = Lib.ToNumber(point[0])-x, Lib.ToNumber(point[1])-y
            cells[#cells+1] = {key=key, distance=dx*dx+dy*dy}
        end
    end
    add(anchor)
    if first and cells[1] then return cells end
    if region then
        local grids = region.m_lisGrids
        for i=0,Lib.ToNumber(grids.Count)-1 do
            add(grids[i])
            if first and cells[1] then return cells end
        end
    else
        local room = areas:CheckArea(anchor, "Room")
        GridMgr:DoAroundKeyLua(anchor, spillRadius, function(_, key)
            key = cell(key)
            if key and (not room or areas:CheckArea(key, "Room")==room) then add(key) end
            return not (first and cells[1])
        end)
    end
    table.sort(cells, function(a,b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.key < b.key
    end)
    return cells
end

function destination:Resolve(map, key, corpse)
    local ok, why = self:Check(map, key)
    if not ok then return nil, why end
    return cell(key)
end

function destination:AtDestination(map, key, corpse)
    key = cell(key)
    return currentMap(map) and key ~= nil and corpse ~= nil and corpse.map == map
        and corpse.IsValid and corpse.IsCorpse and corpse.AtG and cell(corpse.Key) == key or false
end
