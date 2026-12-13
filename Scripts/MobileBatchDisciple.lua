local refine = GameMain:GetMod("ACSMobileBatchDisciple")
local title = "批量炼宝"
local orderName = "RefiningFabao"
local orders = {}
local revision, elapsed = 0, 0

local function number(value)
    if value ~= nil then return type(value) == "number" and value or Lib.ToNumber(value) end
end

local function mapNow()
    local engine = CS.XiaWorld
    local current = engine.World.Instance
    if current and (current.GameMode == engine.g_emGameMode.Normal
        or current.GameMode == engine.g_emGameMode.HardCore) then return current.map end
end

local function actorOnMap(actor, map)
    return map and actor and actor.IsValid and actor.map == map and actor.AtG
        and actor.IsPlayerThing and actor.IsDisciple and not actor.IsGod and not actor.IsDeath
end

local function itemOnMap(item, map)
    if not item or not item.IsValid or item.map ~= map or not item.AtG or not item.Actable
        or item.InDark or item.IsHide or item.IsEnemyThing or item.IsInRemote or item.LockSelf
        or item.IsFaBao or (number(item.FSItemState) or 0) > 0 or (number(item.StoryCMD) or 0) ~= 0
        or (number(item.InWhoseHand) or 0) > 0 or (number(item.InWhoseBag) or 0) > 0
        or (number(item.EquipByWho) or 0) > 0
        or (item.CMDLock and item.CMDLock.IsLocked) then return end
    local def = item.def and item.def.Item
    local engine = CS.XiaWorld
    local labels = engine.g_emItemLable
    if not def or def.Lable == labels.FightFabao or def.Lable == labels.TreasureFabao
        or def.Lable == labels.Esoterica then return end
    local spirits = engine.TongLingMgr and engine.TongLingMgr.Instance
    if spirits and spirits:GetTongLingData(number(item.ID)) then return end
    local count = number(item.FreeCount)
    if count == nil and item.Lock then count = number(item.Lock.FreeCount) end
    if count and count > 0 and (number(item.Rate) or 0) > 0 then return count end
end

-- Item.Lable is inherited by crafted and named variants. Author is a
-- maker's signature, not an ownership lock or a reason to reject an item.
local categories = {
    {"武器","Weapon"},
    {"衣装","Hat Clothes Trousers Cape"},
    {"工具饰物","Tool Horse Treasure"},
    {"丹药","Dan Drug"},
    {"符箓灵物","Spell SpellPaper SoulCrystal LingStone"},
    {"金石木料","Wood WoodBlock Rock RockBlock Metal MetalBlock BambooBlock"},
    {"其他材料","Plant PlantProduct Leather Cloth Bone LeftoverMaterial SPStuffCategories"},
    {"食物食材","Food Meat Ingredient"},
    {"其他",""},
}
local function labelGroups(labels)
    local groups = {}
    for _,group in ipairs(categories) do
        for key in group[2]:gmatch("%S+") do
            groups[key] = group[1]
            local ok,value = pcall(function() return labels[key] end)
            if ok and value ~= nil then
                groups[value],groups[tostring(value)] = group[1],group[1]
            end
        end
    end
    return groups
end

local function candidate(item, map, groups, indexed)
    local id = item and number(item.ID)
    if not id or indexed[id] then return end
    local free = itemOnMap(item,map)
    if not free then return end
    local def,stuff = item.def,item.StuffDef
    local tag = def.Item.Lable
    local group = groups[tag] or groups[tostring(tag)] or "其他"
    local named,name = pcall(item.GetName,item)
    if not named or not name or name=="" then name=def.ThingName or def.Name end
    local maker = item.Author or ""
    local material = stuff and (stuff.ThingName or stuff.Name) or ""
    local quality
    if item.GetQuality then
        local graded,value = pcall(item.GetQuality,item)
        if graded then quality=number(value) end
    end
    local rate = number(item.Rate)
    local parts = {rate.."品"}
    if quality and quality>=0 then parts[#parts+1]="品质 "..math.floor(quality+0.5) end
    if material~="" and not name:find(material,1,true) then parts[#parts+1]=material end
    if maker~="" then parts[#parts+1]=maker.."制" end
    return {id=id,definition=def.Name,iconDef=def,name=name,group=group,available=free,
        detail=table.concat(parts," · "),search=table.concat({name,def.ThingName or "",def.Name,
            material,maker,group,tostring(id)}," ")}
end

local function scan(map)
    local engine = CS.XiaWorld
    local groups = labelGroups(engine.g_emItemLable)
    local kind = engine.g_emThingType.Item
    local rows,indexed = {},{}
    local function collect(list)
        for i=0,(list and number(list.Count) or 0)-1 do
            local ok,row = pcall(candidate,list[i],map,groups,indexed)
            if ok and row then
                rows[#rows+1],indexed[row.id] = row,row
            end
        end
    end
    collect(engine.ThingMgr.Instance:GetThingList(kind))
    -- Some builds also expose the map's local type list. A newly dropped
    -- product can be in just one index. Never iterate every tile.
    local ok,localList = pcall(function()
        local dict = map.Things and map.Things.m_TypeThings
        if dict and (not dict.ContainsKey or dict:ContainsKey(kind)) then return dict[kind] end
    end)
    if ok then collect(localList) end
    table.sort(rows,function(a,b)
        if a.name~=b.name then return a.name<b.name end
        return a.id<b.id
    end)
    local lists={["全部"]=rows}
    for _,row in ipairs(rows) do
        local group=lists[row.group]
        if not group then group={};lists[row.group]=group end
        group[#group+1]=row
    end
    return lists,indexed
end

local function message(text)
    world:ShowMsgBox(text, title)
end

function refine:InterruptLeisure(actor)
    local engine=actor and actor.JobEngine
    local job=engine and engine.CurJob
    local name=job and job.jobdef and job.jobdef.Name
    if (name=="JobLookAtSky" or name=="JobPlayWithBuilding") and engine:CanInterruptJob() then
        job:InterruptJob()
    end
end

-- Carry the skipped count down the saved queue, so a busy warehouse
-- produces a single notice instead of a popup for each missing stack.
local function advance(queue,actor,skipped)
    local task=table.remove(queue,1)
    local missed=(task.missed or 0)+(skipped and task.count or 0)
    if missed==0 then return end
    if queue[1] then queue[1].missed=missed;return end
    local text=actor.Name.." 的炼宝安排已处理，因物品不可用或指令未受理，跳过 "..missed.." 件。"
    if WorldLua and WorldLua.AddMsg and pcall(WorldLua.AddMsg,WorldLua,text) then return end
    message(text)
end

local function worker(actor, map, queue, manager)
    if not actorOnMap(actor, map) or not actor.CanDoAction
        or actor:CheckCommandSingle(orderName, false) then return end
    while queue[1] do
        local task = queue[1]
        local item = manager:FindThingByID(task.id)
        if not itemOnMap(item, map) or item.def.Name ~= task.definition then
            -- A drop or reservation can briefly lock the original stack.
            -- Keep its place for six checks. Never substitute a similar item.
            if item and item.IsValid and item.map==map and item.AtG and item.def.Name==task.definition
                and (task.blocked or 0)<6 then
                task.blocked=(task.blocked or 0)+1
                return
            end
            advance(queue,actor,true)
        else
            task.blocked=nil
            local rate = number(item.Rate)
            if (number(actor.LingV) or 0) < rate * rate * 500 then return end
            local engine = CS.XiaWorld
            local ok, command = pcall(actor.AddCommand, actor, orderName,
                engine.g_emItemLable.FightFabao, item, CS.XLua.Cast.Int32(0))
            if (ok and command) or actor:CheckCommandSingle(orderName, false) then
                task.count = task.count - 1
                if task.count <= 0 then advance(queue,actor,false) end
                pcall(refine.InterruptLeisure,refine,actor)
            else
                -- A rejected native command leaves the object untouched.
                advance(queue,actor,true)
            end
            return
        end
    end
end

function refine:OnStep(delta)
    if not next(orders) or type(delta) ~= "number" or delta <= 0 then return end
    elapsed = elapsed + delta
    if elapsed < 0.5 then return end
    elapsed = 0
    local map = mapNow()
    if not map then return end
    local manager = CS.XiaWorld.ThingMgr.Instance
    for id,queue in pairs(orders) do
        local actor = manager:FindThingByID(id)
        if actor and (not actor.IsValid or actor.IsDeath or not actor.IsPlayerThing) then
            orders[id] = nil
        else
            local task=queue[1]
            local ok=pcall(worker, actor, map, queue, manager)
            if not ok and actor and task and queue[1]==task then advance(queue,actor,true) end
            if not queue[1] then orders[id] = nil end
        end
    end
end

function refine:Open(actor)
    local map = mapNow()
    if not actorOnMap(actor, map) then return end
    if type(actor.AddCommand)~="function" or not CS.XLua or not CS.XLua.Cast then
        message("无法读取原生炼宝指令。");return
    end
    local id = number(actor.ID)
    if orders[id] then
        local existing = orders[id]
        local count = 0
        for _,task in ipairs(existing) do count = count + task.count end
        world:ShowSelectBox("批量炼宝 · 尚有 "..count.." 件待安排", {"取消后续炼宝","返回"},1,1,function(choice)
            if orders[id] == existing and mapNow()==map and actorOnMap(actor,map) and choice
                and number(choice.Count)==1 and number(choice[0])==0 then orders[id]=nil end
        end)
        return
    end
    local menu = GameMain:GetMod("ACSMobileScrollMenu",true)
    if not menu then return end
    revision=revision+1
    local current=revision
    local group,positions="全部",{}
    local counts,sequence={},{}
    local lists,indexed
    local display
    local function active() return revision==current and mapNow()==map and actorOnMap(actor,map) end
    local function close() revision=revision+1;menu:Close(self) end
    local function mark(row,n)
        row.selected=n~=nil
        row.label=row.name..(n and ("  已选 "..n.."/"..row.available) or ("  ×"..row.available))
        row.actions[1].label=n and "取消" or "选择"
    end
    local function change(row,count)
        if count==0 then
            for i,key in ipairs(sequence) do
                if key==row.id then table.remove(sequence,i);break end
            end
            counts[row.id]=nil
        else
            if not counts[row.id] then sequence[#sequence+1]=row.id end
            counts[row.id]=count
        end
        mark(row,counts[row.id])
    end
    local function toggle(row,q,y)
        change(row,counts[row.id] and 0 or 1)
        display(q,y)
    end
    local function quantity(row,q,y)
        local old=counts[row.id]
        CS.Wnd_Message.Show(tostring(old or 1),2,function(raw)
            if raw==nil or not active() or indexed[row.id]~=row or counts[row.id]~=old
                or not menu:IsOpen(self) then return end
            local n=tonumber(raw)
            if not n or n<0 or n>row.available or n~=math.floor(n) then
                message("请输入 0 至 "..row.available.." 的整数。");return
            end
            change(row,n)
            display(q,y)
        end,true,"炼制数量（0 取消此项）",1,0,"")
    end
    local function reload()
        local old=indexed
        lists,indexed=scan(map)
        local changed=false
        for i=#sequence,1,-1 do
            local key=sequence[i]
            local row=indexed[key]
            if not row or row.definition~=old[key].definition then
                table.remove(sequence,i)
                counts[key],changed=nil,true
            elseif row.available<counts[key] then
                counts[key],changed=row.available,true
            end
        end
        for _,row in ipairs(lists["全部"]) do
            row.actions={{run=function(q,y) toggle(row,q,y) end}}
            mark(row,counts[row.id])
            if row.available>1 then
                row.actions[2]={label="数量",run=function(q,y) quantity(row,q,y) end}
            end
        end
        return changed
    end
    local function refresh(q,y)
        local changed=reload()
        display(q,y)
        if changed then message("物品或可用数量已变化，已更新清单。请核对「已选」后再开始。") end
    end
    local function submit(q,y)
        if not active() or orders[id] or #sequence==0 then return end
        local tasks={}
        local manager=CS.XiaWorld.ThingMgr.Instance
        for _,key in ipairs(sequence) do
            local row=indexed[key]
            local item=manager:FindThingByID(key)
            local free=itemOnMap(item,map)
            if not free or item.def.Name~=row.definition or free<counts[key] then
                reload()
                display(q,y)
                message("有物品已被取走、占用或尚未登记，未提交任务。请核对「已选」后再开始。")
                return
            end
            tasks[#tasks+1]={id=key,count=counts[key],definition=row.definition}
        end
        orders[id]=tasks
        close()
        message("已加入炼宝队列。弟子会按顺序炼制，灵气不足时等待恢复。")
    end
    local function switch(row,_,y)
        if group==row.id then return end
        positions[group]={menu:Position(self)}
        group=row.id
        local pos=positions[group] or {}
        display(pos[1],pos[2],y)
    end
    display=function(q,y,leftOffset)
        if not active() then return end
        if leftOffset==nil then leftOffset=select(2,menu:Position(self,true)) end
        local selected,total={},0
        for _,key in ipairs(sequence) do
            selected[#selected+1]=indexed[key]
            total=total+counts[key]
        end
        local tabs={}
        local function tab(key,n)
            tabs[#tabs+1]={id=key,label=key.."  "..n,selected=key==group}
        end
        tab("全部",#lists["全部"])
        tab("武器",lists["武器"] and #lists["武器"] or 0)
        tab("已选",#selected)
        for i=2,#categories do
            local key=categories[i][1]
            if lists[key] or key==group then tab(key,lists[key] and #lists[key] or 0) end
        end
        local shown=group=="已选" and selected or lists[group] or {}
        local function pickMatches(query,offset)
            local needle=(query or ""):lower()
            for _,row in ipairs(shown) do
                if not counts[row.id] and row.search:lower():find(needle,1,true) then change(row,1) end
            end
            display(query,offset)
        end
        local function clear(query,offset)
            for _,row in ipairs(selected) do mark(row,nil) end
            counts,sequence={},{}
            display(query,offset)
        end
        local ok,err=menu:Show(self,{title=title.." · "..actor.Name.." · "..group,
            wide=true,searchable=true,searchPrompt="搜名称、材料、制作者",query=q,offset=y,
            rows=shown,rowActions=true,rowActionSlots=2,tapRow=true,choose=toggle,
            active=active,back=close,close=close,
            empty=group=="已选" and "点物品选取，按选择顺序炼制" or "暂无可炼宝的地面物品，放下后点刷新",
            picker={side="left",fraction=0.23,title="分类",categories=true,searchable=false,
                rows=tabs,choose=switch,offset=leftOffset,empty="暂无分类"},
            footer={title="已选 "..total.." 件",groups={{
                {label="刷新",run=refresh},
                {label="每堆选1",enabled=#shown>0 and group~="已选",run=pickMatches},
                {label="清空已选",enabled=total>0,run=clear},
                {label="开始炼宝",enabled=total>0,primary=true,run=submit},
            }}}})
        if not ok then message("打开炼宝清单失败，"..tostring(err)) end
    end
    reload()
    display("",0,0)
end

function refine:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc,function(_,actor)
        if actorOnMap(actor,mapNow()) then
            GameMain.ACSAddAction(actor,title,"res/Sprs/ui/icon_luru01",
                "GameMain:GetMod('ACSMobileBatchDisciple'):Open(bind)","按类别挑选地面物品，搜索名称、材料或制作者，按顺序逐件炼宝。")
        end
    end,self)
end

function refine:OnSave() return {orders=orders} end
function refine:OnLoad(data)
    revision=revision+1
    orders=type(data)=="table" and type(data.orders)=="table" and data.orders or {}
    elapsed=0
end
function refine:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if menu then menu:Close(self) end
    self:OnLoad()
end
