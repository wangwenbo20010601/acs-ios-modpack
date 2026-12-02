local revive = GameMain:GetMod("ACSCheatRevive")
local offered, offeredMap, busy = {}, nil, {}

local function number(v)
    return type(v)=="number" and v or Lib.ToNumber(v)
end

local function currentMap()
    local w=CS.XiaWorld.World.Instance
    return w and w.map
end

local function condition(n,map)
    if not n or not n.IsValid or n.map~=map or not n.IsSmartRace then return end
    if not n.IsDeath and not n.IsLingering then return end
    local state
    if n.IsCorpse then state="尸体" elseif n.IsLingering then state="弥留" else return end
    if n.InTomb then return state,"遗体已经入葬，请先从坟墓中取出。" end
    if not n.AtG or n.Hide then return end
    if n.IsPuppet then return state,"游戏的复活术无法作用于傀儡。" end
    if n.IsZombie then return state,"游戏的复活术无法作用于尸傀。" end
    if n:HasSpecialFlag(g_emNpcSpecailFlag.FLAG_NOSOUL) then return state,"魂魄已失，游戏的复活术无法生效。" end
    if not n:CanResurrection() then return state,"游戏判定此人当前无法复活。" end
    return state
end

local function affiliation(n)
    local camp=g_emFightCamp
    if n.IsVistor then return n.Camp==camp.Enemy and "敌对访客" or "访客" end
    if n.IsPlayerThing or n.Camp==camp.Player then return "本门" end
    if n.Camp==camp.Enemy then return "敌对" end
    if n.Camp==camp.Friend then return "友方" end
    return "中立"
end

function revive:List()
    offered,offeredMap={},currentMap()
    local rows={}
    if not offeredMap then return rows,"请先载入门派地图。" end
    local mgr=CS.XiaWorld.ThingMgr.Instance
    -- The native manager includes grounded remains as well as living NPCs.
    -- Re-read it for each refresh and filter by the map holding each entity.
    local npcs=mgr:GetThingList(g_emThingType.Npc)
    if not npcs then return rows,"当前地图的人物名单尚未就绪，请稍后刷新。" end
    for i=0,number(npcs.Count)-1 do
        local n=npcs[i]
        local state,reason=condition(n,offeredMap)
        if state then
            local id=number(n.ID)
            if not offered[id] and not busy[id] then
                rows[#rows+1]={id=id,target=n,name=n:GetName(),status=state,group=affiliation(n),reason=reason}
                offered[id]=n
            end
        end
    end
    table.sort(rows,function(a,b)
        if (a.reason==nil)~=(b.reason==nil) then return a.reason==nil end
        if a.name==b.name then return a.id<b.id end
        return a.name<b.name
    end)
    return rows
end

function revive:Apply(id,expectedStatus,selected)
    local n,map=offered[id],currentMap()
    local mgr=CS.XiaWorld.ThingMgr.Instance
    if not n or busy[id] or not map or map~=offeredMap
        or (selected and selected.target~=n) or mgr:FindThingByID(id)~=n then
        return false,"目标已变化，请刷新人物名单后重新选择。"
    end
    offered[id]=nil
    local state,reason=condition(n,map)
    if not state or state~=expectedStatus then return false,"人物状态已变化，请刷新名单。" end
    if reason then return false,reason end
    local name=n:GetName()
    busy[id]=true
    local ok=pcall(function() n:Resurrection() end)
    busy[id]=nil
    if mgr:FindThingByID(id)==n and n.IsValid and n.map==map
        and not n.IsDeath and not n.IsCorpse and not n.IsLingering then
        if not ok then return true,name.."已恢复生存状态，后续原生效果未能确认。" end
        return true,name..(state=="尸体" and "已原地复活。" or "已脱离弥留。")
    end
    return false,"游戏未能救回"..name.."，请刷新名单查看当前状态。"
end

function revive:OnLeave() offered,offeredMap,busy={},nil,{} end
function revive:OnLoad() self:OnLeave() end
function revive:OnSyncLoad() self:OnLeave() end
