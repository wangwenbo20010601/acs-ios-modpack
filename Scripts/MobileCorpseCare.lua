local care = GameMain:GetMod("ACSCorpseCare")
local plants = {
    {"LingZhi_Jin","金 · 琅琊神木"}, {"LingZhi_Mu","木 · 木枯藤"}, {"LingZhi_Shui","水 · 五色金莲"},
    {"LingZhi_Huo","火 · 朱果树"}, {"LingZhi_Tu","土 · 赭黄精"}
}
local groups = {{"Born","相生"},{"Contrary","相克"},{"Same","相同"},{"None","无关"},{"outer","外门"}}
local enabled, rules = {search=false,nurture=false}, {}
local entered, elapsed, generation, pending, warned = false, 0, 0, nil, false
local reserved, reservedMap, reservedFrame = {}, nil, nil

local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function home()
    local w = CS.XiaWorld.World.Instance
    local modes = CS.XiaWorld.g_emGameMode
    if entered and w and not GameMain:IsLoading()
        and (w.GameMode == modes.Normal or w.GameMode == modes.HardCore) then return w.map end
end
function care:IsEnabled(option) return enabled[option]==true end
function care:LastCheckFailed() return warned end
function care:Toggle(option)
    if enabled[option]==nil then return false end
    enabled[option]=not enabled[option]
    elapsed=5
    return enabled[option]
end
function care:OnSave()
    return {search=enabled.search, nurture=enabled.nurture, rules=rules}
end
function care:OnLoad(data)
    data=type(data)=="table" and data or {}
    enabled={search=data.search==true, nurture=data.nurture==true}
    local previous=type(data.rules)=="table" and data.rules or {}
    rules={}
    for _,p in ipairs(plants) do
        local row={}
        for _,g in ipairs(groups) do
            row[g[1]]=type(previous[p[1]])=="table" and previous[p[1]][g[1]]==true
        end
        rules[p[1]]=row
    end
    reserved,reservedMap,reservedFrame={},nil,nil
    pending,warned,elapsed,generation=nil,false,5,generation+1
end
function care:OnEnter() entered=true end
function care:OnLeave() entered=false; self:OnLoad(nil) end
function care:NeedSyncData() return true end
function care:OnSyncSave() return self:OnSave() end
function care:OnSyncLoad(data) self:OnLoad(data) end
care:OnLoad(nil)

local function pick(title,options,callback)
    local stamp,map,done=generation,home(),false
    if not map then return end
    world:ShowSelectBox(title,options,1,1,function(rows)
        if done or generation~=stamp or home()~=map or not rows or number(rows.Count)~=1 then return end
        done=true
        local index=number(rows[0])+1
        if options[index] then
            pending=function() if stamp==generation and home()==map then callback(index) end end
        end
    end)
end
local function pickGroups(p)
    local options={}
    for _,g in ipairs(groups) do options[#options+1]=(rules[p[1]][g[1]] and "已开　" or "已关　")..g[2] end
    options[#options+1]="返回选择灵植"
    pick(p[2].." · 点选开关，优先级从上到下",options,function(i)
        if not groups[i] then care:OpenRules(); return end
        local row,key=rules[p[1]],groups[i][1]
        row[key]=not row[key]
        elapsed=5
        pickGroups(p)
    end)
end
function care:OpenRules()
    generation,pending=generation+1,nil
    local labels={}
    for _,p in ipairs(plants) do
        local active={}
        for _,g in ipairs(groups) do if rules[p[1]][g[1]] then active[#active+1]=g[2] end end
        labels[#labels+1]=p[2].."　"..(#active>0 and table.concat(active,"、") or "全部关闭")
    end
    pick("蕴养规则 · 选择灵植（会消耗符合条件的非本门人形尸体）",labels,function(i) pickGroups(plants[i]) end)
end

local function viable(n,map)
    return n and n.IsValid and n.map==map and n.IsSmartRace and n.IsDeath and n.AtG and not n.Hide
        and n.Actable~=false and not n.IsPlayerThing and n.OCamp~=g_emFightCamp.Player and not n.InTomb
        and not n:HasSpecialFlag(CS.XiaWorld.g_emNpcSpecailFlag.FLAG_BEPICK)
        and not (n.CMDLock and n.CMDLock.IsLocked) and not (n.Lock and n.Lock.IsLocked)
        and not n:CheckCommandSingle("BuryMe",true) and not n:CheckCommandSingle("MoveNpc",true)
        and not n:CheckCommandSingle("Slaughter",true) and not n:CheckCommandSingle("MoveToBed",true)
end

-- A YunYang command belongs to its plant. Inspect its original target, including
-- orders from before a save/load or from the normal game UI, before reusing a corpse.
local function refreshReservations(map)
    local frame=CS.UnityEngine.Time.frameCount
    if map==reservedMap and frame==reservedFrame then return end
    reservedMap,reservedFrame,reserved=map,frame,{}
    if not CS.XiaWorld.CommandMgr.Instance:HasCommand("YunYang") then return end
    local list=CS.XiaWorld.ThingMgr.Instance:GetThingList(g_emThingType.Plant)
    if not list then return end
    for i=0,number(list.Count)-1 do
        local plant=list[i]
        if plant and plant.IsValid and plant.map==map and plant.bLingPlant then
            local cmd=plant:CheckCommandSingle("YunYang",true)
            if cmd then reserved[number(cmd.STargetId)]=true end
        end
    end
end
function care:IsNurtureTarget(map,npc)
    refreshReservations(map)
    return reserved[number(npc.ID)]==true
end
local function relationship(plant,n)
    if not n.IsDisciple then return "outer" end
    local practice=n.PropertyMgr and n.PropertyMgr.Practice
    local gong=practice and practice.Gong
    if not gong then return end
    local x=CS.XiaWorld
    local rel=x.GameDefine.CheckElementRelation(plant.ElementKind,gong.ElementKind)
    for i=1,4 do
        local key=groups[i][1]
        if rel==x.g_emElementRelation[key] then return key end
    end
end
local function anyRule(row)
    for _,g in ipairs(groups) do if row[g[1]] then return true end end
    return false
end
local function nurture(map,candidates)
    local mgr=CS.XiaWorld.ThingMgr.Instance
    local list=mgr:GetThingList(g_emThingType.Plant)
    if not list then return end
    local waiting={}
    for i=0,number(list.Count)-1 do
        local plant=list[i]
        if plant and plant.IsValid and plant.map==map and plant.bLingPlant and not plant.IsHide then
            local row=rules[plant.def.Name]
            if row and anyRule(row) and plant.PlantState~=CS.XiaWorld.g_emPlantState.HarvestedDie
                and plant:CanYunYang() and not plant:CheckCommandSingle("YunYang",true) then
                waiting[#waiting+1]={plant=plant,row=row}
            end
        end
    end
    for _,g in ipairs(groups) do
        for _,entry in ipairs(waiting) do
            if not entry.assigned and entry.row[g[1]] then
                local plant=entry.plant
                for _,n in ipairs(candidates) do
                    local id=number(n.ID)
                    if not reserved[id] and relationship(plant,n)==g[1] and plant:CanYunYang(n) then
                        local cmd=plant:AddCommandIfNotExist("YunYang",n.ID,1)
                        if cmd and number(cmd.STargetId)==id then
                            reserved[id],entry.assigned=true,true
                            break
                        end
                    end
                end
            end
        end
    end
end
local function run(map)
    local npcs=map.Things:GetNpcsLua(nil)
    if not npcs then return end
    local candidates={}
    refreshReservations(map)
    for i=0,number(npcs.Count)-1 do
        local n=npcs[i]
        if viable(n,map) and not reserved[number(n.ID)] then
            local searching=n:CheckCommandSingle("Seach",true)
            if enabled.search and not searching and n.CanSearch and n.Equip then
                local items=n.Equip:GetEquipAll()
                if items and number(items.Count)>0 then searching=n:AddCommandIfNotExist("Seach") end
            end
            if enabled.nurture and not searching and n.IsCorpse then candidates[#candidates+1]=n end
        end
    end
    if #candidates>0 then nurture(map,candidates) end
end
function care:OnRender()
    if pending then local action=pending; pending=nil; action() end
end
function care:OnStep(dt)
    if not entered or not (enabled.search or enabled.nurture) then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<(GameMain.ACSBackgroundInterval and GameMain.ACSBackgroundInterval(5) or 5) then return end
    elapsed=0
    local map=home()
    if not map then return end
    local ok=pcall(run,map)
    if not ok and not warned then world:ShowMsgBox("当前版本未能检查搜身或蕴养任务。","自动作业助手") end
    warned=not ok
end
