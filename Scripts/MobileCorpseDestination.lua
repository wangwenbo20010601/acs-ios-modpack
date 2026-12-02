local destination = GameMain:GetMod("ACSCorpseDestination")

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

-- ThingsData keeps a list of NPCs per cell. Living NPCs, other corpses and
-- loose items therefore do not require assigning a different destination.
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
