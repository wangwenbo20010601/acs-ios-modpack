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
        or (number(item.EquipByWho) or 0) > 0 or (item.Author and item.Author ~= "")
        or (item.CMDLock and item.CMDLock.IsLocked) then return end
    local def = item.def and item.def.Item
    local engine = CS.XiaWorld
    local labels = engine.g_emItemLable
    if not def or def.Lable == labels.FightFabao or def.Lable == labels.TreasureFabao
        or def.Lable == labels.Esoterica then return end
    if engine.TongLingMgr and engine.TongLingMgr.Instance:GetTongLingData(number(item.ID)) then return end
    local count = number(item.FreeCount)
    if count and count > 0 and (number(item.Rate) or 0) > 0 then return count end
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

local function worker(actor, map, queue, manager)
    if not actorOnMap(actor, map) or not actor.CanDoAction
        or actor:CheckCommandSingle(orderName, false) then return end
    while queue[1] do
        local task = queue[1]
        local item = manager:FindThingByID(task.id)
        if not itemOnMap(item, map) or item.def.Name ~= task.definition then
            table.remove(queue, 1)
        else
            local rate = number(item.Rate)
            if (number(actor.LingV) or 0) < rate * rate * 500 then return end
            local engine = CS.XiaWorld
            local ok, command = pcall(actor.AddCommand, actor, orderName,
                engine.g_emItemLable.FightFabao, item, CS.XLua.Cast.Int32(0))
            if (ok and command) or actor:CheckCommandSingle(orderName, false) then
                task.count = task.count - 1
                if task.count <= 0 then table.remove(queue, 1) end
                pcall(refine.InterruptLeisure,refine,actor)
            else
                -- A rejected native command leaves the object untouched.
                table.remove(queue, 1)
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
            pcall(worker, actor, map, queue, manager)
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
    local engine = CS.XiaWorld
    local list = engine.ThingMgr.Instance:GetThingList(engine.g_emThingType.Item)
    local candidates = {}
    for index=0,(list and number(list.Count) or 0)-1 do
        local item = list[index]
        local free = itemOnMap(item,map)
        if free then
            candidates[#candidates+1]={id=number(item.ID),label=item:GetName(),item=item,available=free,rate=number(item.Rate)}
        end
    end
    if #candidates==0 then message("当前地图没有可炼宝的地面物品。");return end
    table.sort(candidates,function(a,b)
        if a.label~=b.label then return a.label<b.label end
        return a.id<b.id
    end)
    revision=revision+1
    local current=revision
    local counts, sequence = {}, {}
    local function active() return revision==current and mapNow()==map and actorOnMap(actor,map) end
    local function close() revision=revision+1;menu:Close(self) end
    local function display(query,offset)
        if not active() then return end
        local total=0
        for _,row in ipairs(candidates) do
            local selected=counts[row.id] or 0
            row.detail=string.format("第 %s 品 · 可用 %d · 已选 %d",row.rate,row.available,selected)
            total=total+selected
        end
        local function submit()
            if not active() or orders[id] then return end
            local tasks={}
            for _,row in ipairs(sequence) do
                local free=itemOnMap(row.item,map)
                local count=math.min(counts[row.id] or 0,free or 0)
                if count>0 then tasks[#tasks+1]={id=row.id,count=count,definition=row.item.def.Name} end
            end
            if #tasks==0 then message("请至少选一件仍可使用的物品。");return end
            orders[id]=tasks
            close()
            message("已加入炼宝队列。弟子会按顺序炼制，灵气不足时等待恢复。")
        end
        menu:Show(self,{title=title.." · "..actor.Name,notice="已选 "..total.." 件",
            rows=candidates,searchable=true,query=query,offset=offset,active=active,back=close,
            actions={{label="开始炼宝",run=submit}},choose=function(row,q,p)
                local free = itemOnMap(row.item,map)
                if not active() or not free then return end
                local old = counts[row.id]
                CS.Wnd_Message.Show(tostring(old or 1),2,function(raw)
                    if not active() or raw==nil or counts[row.id]~=old then return end
                    local count=tonumber(raw)
                    if not count or count<0 or count>free or count~=math.floor(count) then
                        message("请输入 0 至 "..free.." 的整数。");return
                    end
                    if old==nil then sequence[#sequence+1]=row end
                    counts[row.id]=count
                    display(q,p)
                end,true,"炼制数量（0 取消此项）",1,0,"")
            end})
    end
    display()
end

function refine:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc,function(_,actor)
        if actorOnMap(actor,mapNow()) then
            GameMain.ACSAddAction(actor,title,"res/Sprs/ui/icon_luru01",
                "GameMain:GetMod('ACSMobileBatchDisciple'):Open(bind)","选取地面物品，由弟子逐件炼宝。")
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
