local mod=GameMain:GetMod("ACSMobileBatchActions")
local title="批量操作"
local orders,elapsed={},0

local function num(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function currentMap()
    local w=CS.XiaWorld.World.Instance
    return w and w.map
end
local function selection()
    return CS.XiaWorld.UILogicMode_Select.Instance.SelectThings
end
local function msg(text) world:ShowMsgBox(text,title) end
local function manager() return CS.XiaWorld.ThingMgr.Instance end
local function grounds(t,map)
    return t and t.IsValid and t.AtG and t.map==map
end
local function disciple(n,map)
    return grounds(n,map) and n.IsAlive and not n.IsDeath and not n.IsLingering
        and n.IsSmartRace and not n.IsPuppet and n.Camp==g_emFightCamp.Player
end
local function edible(t,map)
    if not grounds(t,map) or t.ThingType~=g_emThingType.Item or t.ActDisable or t.ActLogicDisable then return false end
    return not t.LockSelf and t:EatAble()
end
local function typeOf(t) return num(t.Rate or t.def.Rate) end
local function same(t,name,rate)
    return t.def.Name==name and typeOf(t)==rate
end

function mod:QueueFood(map,item,npcs,count)
    assert(currentMap()==map and edible(item,map),"请选择可食用的食物或丹药。")
    assert(type(count)=="number" and count%1==0 and count>=1 and count<=10,"每人须安排 1 至 10 次。")
    local added,existing=0,{}
    for _,entry in ipairs(orders) do existing[entry.npc]=true end
    for _,n in ipairs(npcs) do
        if disciple(n,map) and not existing[num(n.ID)] and item:CheckCanUse(n) then
            orders[#orders+1]={npc=num(n.ID),name=item.def.Name,rate=typeOf(item),left=count}
            existing[num(n.ID)]=true
            added=added+1
        end
    end
    return added
end

function mod:OnStep(dt)
    if #orders==0 then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<0.6 then return end
    elapsed=0
    local map=currentMap()
    if not map then return end
    local mgr=manager()
    local supplies={}
    local list=mgr:GetThingList(g_emThingType.Item)
    for i=0,num(list.Count)-1 do
        local t=list[i]
        if edible(t,map) then supplies[#supplies+1]=t end
    end
    local kept,unfilled={},0
    for _,entry in ipairs(orders) do
        local ok,keep=pcall(function()
            local n=mgr:FindThingByID(entry.npc)
            if not disciple(n,map) then return false end
            local cmd=n:CheckCommandSingle("EatItem",false)
            if cmd then return true end
            if entry.left==0 then return false end
            local waiting=false
            for _,t in ipairs(supplies) do
                if same(t,entry.name,entry.rate) and grounds(t,map) and t:CheckCanUse(n) then
                    -- EatItem reserves one unit, and native FreeCount already excludes it.
                    if num(t.FreeCount)<1 then
                        waiting=true
                    elseif n:AddCommandIfNotExist("EatItem",t) then
                        entry.left=entry.left-1
                        return true
                    end
                end
            end
            if waiting then return true end
            unfilled=unfilled+entry.left
            return false
        end)
        if ok and keep then kept[#kept+1]=entry
        elseif not ok then
            unfilled=unfilled+entry.left
            print("[ACSMobileBatchActions] "..tostring(keep))
        end
    end
    orders=kept
    if unfilled>0 then msg("物品不足或弟子当前无法食用，有 "..unfilled.." 次未能排入。") end
end

function mod:Eat(item)
    local map=currentMap()
    if not map or not edible(item,map) then msg("请先在地图上点选可食用的食物或丹药。");return end
    local list=map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    local people,selected={},{}
    for i=0,num(list.Count)-1 do
        local n=list[i]
        if disciple(n,map) and item:CheckCanUse(n) then people[#people+1]=n end
    end
    if #people==0 then msg("当前没有能食用该物品的本门弟子。");return end
    local scroll=GameMain:GetMod("ACSMobileScrollMenu")
    local connector=GameMain:GetMod("ACSMobileShortcutMenu",true)
    local back=connector and connector:CaptureReturn() or nil
    local times=1
    local function show(query,offset)
        local rows,count={},0
        for _,n in ipairs(people) do
            local id=num(n.ID)
            if selected[id] then count=count+1 end
            rows[#rows+1]={label=(selected[id] and "✓  " or "    ")..n:GetName(),id=id}
        end
        local function submit()
            if currentMap()~=map then return end
            local picked={}
            for _,n in ipairs(people) do if selected[num(n.ID)] then picked[#picked+1]=n end end
            local ok,result=pcall(mod.QueueFood,mod,map,item,picked,times)
            if ok then
                if result==0 then msg("请至少选择一名尚未安排批量食用的可用弟子。")
                else scroll:Close(mod);msg("已为 "..result.." 名弟子排入食用，每人 "..times.." 次。") end
            else msg(tostring(result):gsub("^.-:%d+:%s*","")) end
        end
        local ok,why=scroll:Show(mod,{title="批量食用 · "..item:GetName(),rows=rows,
            notice="已选 "..count.." 人 · 每人 "..times.." 次",
            query=query,offset=offset,searchable=true,active=function() return currentMap()==map end,
            back=back,choose=function(row,q,y) selected[row.id]=not selected[row.id];show(q,y) end,
            actions={
                {label=count==#people and "取消全选" or "全选",run=function(q,y)
                    local mark=count~=#people
                    for _,n in ipairs(people) do selected[num(n.ID)]=mark end
                    show(q,y)
                end},
                {label="次数 "..times,run=function(q,y)
                    times=({[1]=3,[3]=5,[5]=10,[10]=1})[times];show(q,y)
                end},
                {label="确认食用",run=submit},
            }})
        if not ok then msg(tostring(why)) end
    end
    local windows=GameMain:GetMod("Windows",true)
    local w=windows and windows:GetWindow("ModListWindow")
    if w and w.window and w.window.isShowing then w:Hide() end
    show()
end

function mod:Slaughter(selectionList)
    local map=currentMap()
    local entries,seen={},{}
    if not selectionList then return end
    for i=0,num(selectionList.Count)-1 do
        local t=selectionList[i]
        if grounds(t,map) and t.ThingType==g_emThingType.Npc and t.IsCorpse and t.IsDeath
            and not t.IsSmartRace and not t.InTomb and not t.IsPuppet and not t.IsLingShou
            and t.CanBeSlaughter and not (t.CMDLock and t.CMDLock.IsLocked)
            and not t:CheckCommandSingle("Slaughter",false) then
            local id=num(t.ID)
            if not seen[id] then entries[#entries+1]=t;seen[id]=true end
        end
    end
    local count=0
    for _,t in ipairs(entries) do
        if t:AddCommandIfNotExist("Slaughter") then count=count+1 end
    end
    msg("已标记 "..count.." 具动物尸体，弟子会按原生工作安排屠宰。")
end

function mod:OnSave() return {orders=orders} end
function mod:OnLoad(data)
    orders=type(data)=="table" and type(data.orders)=="table" and data.orders or {}
    elapsed=0
end
function mod:OnEnter()
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter.register then
        adapter:register("批量操作","批量食用",function()
            local list=selection()
            mod:Eat(list and num(list.Count)==1 and list[0] or nil)
        end)
        adapter:register("批量操作","批量屠宰选中动物尸体",function() mod:Slaughter(selection()) end)
        adapter:register("批量操作","取消后续批量食用",function()
            orders={};msg("已取消后续批量食用。已交给游戏的食用指令会继续执行。")
        end)
    end
end
function mod:OnLeave()
    GameMain:GetMod("ACSMobileScrollMenu"):Close(self)
    self:OnLoad(nil)
end
