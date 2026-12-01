local items=GameMain:GetMod("ACSCheatItems")
local names, groups, byId, allRows

local function loadCatalog()
    if names then return true end
    local catalog=GameMain:GetMod("ACSCheatCatalog",true)
    if not catalog or not catalog.groups then return false end
    names,groups,byId,allRows={},{},{},{}
    for _,group in ipairs(catalog.groups) do
        local rows={}
        names[#names+1]=group.name
        groups[group.name]=rows
        for _,pair in ipairs(group.items) do
            local row={id=pair[1], name=pair[2], category=group.name}
            rows[#rows+1]=row
            allRows[#allRows+1]=row
            byId[row.id]=row
        end
    end
    return true
end
function items:Categories()
    if loadCatalog() then return names end
    return {}
end
function items:List(category)
    if not loadCatalog() then return {} end
    if category==nil then return allRows end
    return groups[category] or {}
end

local function numeric(value)
    if type(value) == "number" then return value end
    if type(value) == "table" or type(value) == "userdata" then
        local ok, n = pcall(Lib.ToNumber, value)
        if ok and type(n) == "number" then return n end
    end
end

local function placement(map,anchor)
    local key = numeric(anchor)
    if not key and anchor then
        if not anchor.IsValid or anchor.map~=map or not anchor.IsPlayerThing then
            return nil,"请重新选择当前地图上的本门弟子或建筑。"
        end
        key=numeric(anchor.Key)
    elseif not anchor then
        key=numeric(map.BornCenter)
    end
    if type(key)~="number" or key<=0 or key~=math.floor(key)
        or not map:KeyVaild(key) or map:IsInDark(key,true) then
        return nil,"没有找到可见的落点。请先点选地图上的本门弟子或建筑。"
    end
    return key
end

local function countDrops(map,def,drops)
    -- dispersed=true makes the engine return *new* stacks, not pre-existing
    -- stacks whose final Count may include items the player already owned.
    local total,seen=0,{}
    for i=0,numeric(drops.Count)-1 do
        local t=drops[i]
        if not (t and t.IsValid and t.AtG and t.map==map and t.def==def) then return nil end
        local id, count = numeric(t.ID), numeric(t.Count)
        if not id or seen[id] or not count or count<=0 or map.Things:GetItemAtGrid(numeric(t.Key))~=t then return nil end
        seen[id]=true
        total=total+count
    end
    return total
end

local function spawn(id,count,anchor)
    if not loadCatalog() then return false,"物品目录尚未就绪。" end
    local row=byId[id]
    if not row then return false,"这个物品不在移动版添加目录中。" end
    count=tonumber(count)
    if not count or count~=math.floor(count) or count<1 or count>999 then
        return false,"请输入 1 到 999 之间的整数。"
    end
    local engine=CS.XiaWorld
    local world=engine.World.Instance
    local map=world and world.map
    if not map then return false,"请先载入门派地图。" end
    local key,why=placement(map,anchor)
    if not key then return false,why end
    local def=engine.ThingMgr.Instance:GetDef(g_emThingType.Item,id,false)
    local limit = def and numeric(def.MaxStack)
    if not def or def.Name~=id or not limit or limit<1 then
        return false,"当前游戏没有可用的「"..row.name.."」物品定义。"
    end
    -- Native generation searches nearby cells, splits at the modded stack cap,
    -- marks drops found and issues the normal hauling command.
    local executed,drops=pcall(map.DropOriginalItems,map,id,count,key,true,true,0,false,true)
    if not executed or not drops then
        return false,"游戏未返回完整的掉落结果，请先检查落点附近。"
    end
    local ok,total=pcall(countDrops,map,def,drops)
    if not ok or not total or total>count then
        return false,"无法核对掉落数量，请先检查落点附近。"
    end
    if total<count then
        return false,"附近可用空格不足，「"..row.name.."」实际放下了 "..total.." / "..count.." 个。"
    end
    return true,"已在落点附近添加「"..row.name.."」×"..total.."。"
end
function items:Spawn(id,count,anchor)
    local ok,success,message=pcall(spawn,id,count,anchor)
    if not ok then return false,"无法读取本图的物品或落点，请检查现场后重新选择。" end
    return success,message
end
