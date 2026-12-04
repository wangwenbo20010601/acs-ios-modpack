local items=GameMain:GetMod("ACSCheatItems")
local names, groups, byId, allRows
local starKey="ACSCommunityIOS.ItemFavorites.v1"
local stars
local readFailed
local damagedPills={
    Item_Dan_Fail1="六品·缩小",Item_Dan_Fail2="六品·变大",Item_Dan_Fail3="六品·生疮",
    Item_Dan_Fail4="九品·紫毁",Item_Dan_Fail5="六品·昏迷",
}
local goldenGroups={"扩充灵气上限","突破准备","精元与恢复","灵伤与五行伤"}
local dlcGroup="DLC 物品"
local dlcNames={
    WuDang="武当",Panda="竹林深处",ShangGuJuShou="上古巨兽",
    HongChenZhongSheng="红尘乱世",MiFaXuanZhang="秘法玄章",YaoZuJueQi="妖族崛起",
}
-- The remedies are indexed by the injury they cure. Several names describe
-- the element of the medicine, which is different from the injury's element.
local golden={
    {
        {"Item_EarthEssence","地母灵液可增加灵气上限并补精元，多次服用后扩充效果递减。"},
        {"Item_RedGinseng","内门服用可略增灵气上限和恢复力，多次服用效果递减。"},
        {"Item_PurpleGanodermaLucidum","内门服用可略增灵气上限，另可延寿，多次服用效果递减。"},
        {"Item_Dan_LingYuanZhong","服用灵源种可大幅提高灵气上限。"},
        {"Item_Dan_SanHuaHuangJing","武当丹药，可固定提高灵气上限。多次服用后效果递减。"},
        {"Item_BossLong_Meat","蛟龙血肉提高灵气上限并延寿，效果逐次递减。"},
        {"Item_BossFeng_Meat","凶凤血肉提高灵气上限并延寿，效果逐次递减。"},
        {"Item_EarthEssence1","可扩充气海，但会永久影响心性。"},
        {"Item_Dan_Fail4","俗称紫毁。可提升灵气上限，也会灼伤五脏、扣减寿元 20 年。"},
    },{
        {"Item_Dan_CalmDown","突破前可用来稳定心境。"},
        {"Item_BasePracticeDrug","内门服用可暂时提高神识、根骨、悟性。"},
        {"Item_LingStone","服用可回补 500 点灵气，并暂时提升灵气亲和。"},
        {"Item_LingCrystal","回补 20000 点灵气，暂时大幅提高灵气亲和。"},
        {"Item_Dan_Ling","恢复灵气并暂时加快回气。按原版说明，一般需结丹期以上才能承受。"},
        {"Item_Dan_IncreaseLife3","提高五维并延寿，第一次服用效果最佳。"},
        {"Item_Dan_FiveBaseFromLife","五维提高一成，代价是折寿一甲子。"},
    },{
        {"Item_LingWater","灵初露可补充精元，并在短时间内大幅提高身体恢复速度。"},
        {"Item_YuanHunLu","恢复元神损伤，代价是悟性降低一成。"},
        {"Item_Dan_JingYuan","七天内增加精元生成与转化，同时加快饱食消耗。"},
        {"Item_Dan_JingYuan2","十四天内增加精元生成与转化，同时加快饱食消耗。"},
    },{
        {"Item_Dan_DredgeQi1","用于标有「灵」的伤势。"},
        {"Item_Dan_DredgeQi","用于标有「灵」的伤势。"},
        {"Item_Dan_WuLingSan","可缓慢化解金、木、水、火、土五类内门伤势。"},
        {"Item_Dan_CureFiveElementDamage","可较快化解金、木、水、火、土五类内门伤势。"},
        {"Item_Dan_CureHuoDamage","火真丹化解「金」伤。"},
        {"Item_Dan_CureJinDamage","庚金万化丸化解「木」伤。"},
        {"Item_Dan_CureTuDamage","定坤丹化解「水」伤。"},
        {"Item_Dan_CureShuiDamage","天一承气散化解「火」伤。"},
        {"Item_Dan_CureMuDamage","碧春丹化解「土」伤。"},
    }
}

local function favorites(retry)
    if stars or readFailed and not retry then return stars end
    local ok,saved=pcall(function() return CS.UnityEngine.PlayerPrefs.GetString(starKey,"") end)
    readFailed=not ok or type(saved)~="string"
    if readFailed then return nil end
    stars={}
    for id in saved:gmatch("[^\n]+") do stars[id]=true end
    return stars
end

function items:IsStarred(id)
    local current=favorites()
    return current and current[id]==true
end

function items:GoldenSections() return goldenGroups end

local function loadCatalog()
    if names then return true end
    local catalog=GameMain:GetMod("ACSCheatCatalog",true)
    if not catalog or not catalog.groups then return false end
    names,groups,byId,allRows={},{},{},{}
    local dlcRows={}
    for _,group in ipairs(catalog.groups) do
        local rows={}
        names[#names+1]=group.name
        groups[group.name]=rows
        for _,pair in ipairs(group.items) do
            local note=damagedPills[pair[1]]
            local row={id=pair[1],name=note and (pair[2].."（"..note.."）") or pair[2],
                category=group.name,dlc=dlcNames[pair[3]]}
            rows[#rows+1]=row
            allRows[#allRows+1]=row
            byId[row.id]=row
            if row.dlc then dlcRows[#dlcRows+1]=row end
        end
    end
    names[#names+1],groups[dlcGroup]=dlcGroup,dlcRows
    for i,section in ipairs(golden) do
        local rows={}
        for _,entry in ipairs(section) do
            local row=byId[entry[1]]
            if row then
                row.hint=entry[2]
                rows[#rows+1]=row
            end
        end
        groups[goldenGroups[i]]=rows
    end
    return true
end
function items:ToggleStar(id)
    if not loadCatalog() or not byId[id] then return false,"未找到要收藏的物品。" end
    local current=favorites(true)
    if not current then return false,"暂时无法读取原有收藏，请稍后再试。" end
    local prefs=CS.UnityEngine.PlayerPrefs
    local selected={}
    for key in pairs(current) do if key~=id then selected[#selected+1]=key end end
    if not current[id] then selected[#selected+1]=id end
    table.sort(selected)
    local value=table.concat(selected,"\n")
    local previous
    local ok=pcall(function()
        previous=prefs.GetString(starKey,"")
        prefs.SetString(starKey,value)
        prefs.Save()
        assert(prefs.GetString(starKey,"")==value)
    end)
    if not ok then
        if previous then pcall(function() prefs.SetString(starKey,previous);prefs.Save() end) end
        stars=nil
        return false,"星标未能保存，请重新打开收藏。"
    end
    current[id]=not current[id] or nil
    return true,current[id] and "已加入星标收藏。" or "已取消星标。"
end
function items:Categories()
    if loadCatalog() then return names end
    return {}
end
function items:List(category)
    if not loadCatalog() then return {} end
    if category==nil then return allRows end
    if category=="星标收藏" then
        local rows={}
        local current=favorites(true)
        if not current then return rows,"暂时无法读取收藏，请稍后再点「星标收藏」。" end
        for _,row in ipairs(allRows) do if current[row.id] then rows[#rows+1]=row end end
        return rows
    end
    return groups[category] or {}
end

local function numeric(value)
    if type(value) == "number" then return value end
    if type(value) == "table" or type(value) == "userdata" then
        local ok, n = pcall(Lib.ToNumber, value)
        if ok and type(n) == "number" then return n end
    end
end

function items:Definition(id)
    local engine=CS.XiaWorld
    local def=engine.ThingMgr.Instance:GetDef(g_emThingType.Item,id,false)
    local limit=def and numeric(def.MaxStack)
    if def and def.Name==id and limit and limit>=1 then return def end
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
    local def=items:Definition(id)
    if not def then
        local detail=row.dlc and ("请确认当前存档已加载「"..row.dlc.."」DLC。") or ""
        return false,"当前游戏未加载「"..row.name.."」的可用物品定义。"..detail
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
