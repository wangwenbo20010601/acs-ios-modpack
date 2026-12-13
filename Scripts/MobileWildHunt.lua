local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local hunt = GameMain:GetMod("ACSWildHunt")
local title = "一键击杀小动物"
local protected = {Lushu=true, Fei=true}
local allTargets
local queue, active, finished = {}, nil, false
local owner, jobId, cmdId, cmdName, adopted, legacyTarget, stopping
local tickTime, scanTime, dirty, scanWarning, entered = 0, 0, true, false, false

local function number(v) return type(v) == "number" and v or Lib.ToNumber(v) end
local function currentMap()
    local worldType = CS.XiaWorld.World
    return worldType and worldType.Instance and worldType.Instance.map
end
local function manager()
    local thingType = CS.XiaWorld.ThingMgr
    return thingType and thingType.Instance
end
local function message(text) world:ShowMsgBox(text, title) end
local function hunter(n, map)
    return n and n.IsValid and n.map == map and n.ThingType == g_emThingType.Npc and n.IsAlive
        and not n.IsDeath and not n.IsPuppet and n.Camp == g_emFightCamp.Player and n.IsSmartRace
end
local function wildlife(n, map)
    return n and n.IsValid and n.map == map and n.ThingType == g_emThingType.Npc
        and n.CanBeHunting and not n.IsDeath and not n.BrAnimalData and not n.IsLingShou
        and n.Camp == g_emFightCamp.None and not n.IsPuppet
        and n.Race and n.Race.RaceType == CS.XiaWorld.g_emNpcRaceType.Animal
        and not protected[n.RaceDefName]
end
local function npcs(map)
    -- The map list also sees newly spawned creatures before global lists are refreshed.
    local things = map.Things
    if things and things.GetNpcsLua then return things:GetNpcsLua(nil) end
    return manager():GetThingList(g_emThingType.Npc)
end
local function findNpc(map,id)
    local npc=manager():FindThingByID(id)
    if npc and npc.IsValid and npc.map==map then return npc end
    local things=map.Things
    return things and things.GetNpcByID and things:GetNpcByID(id)
end
local function refill(worker, map, list)
    local order, seen = {}, {}
    local origin = worker.Pos
    for _, id in ipairs(queue) do seen[id] = true end
    if not list then return 0 end
    for i=0,number(list.Count)-1 do
        local n = list[i]
        if wildlife(n, map) then
            local id = number(n.ID)
            if id ~= active and not seen[id] then
                local p = n.Pos
                local dx, dz = number(p.x)-number(origin.x), number(p.z)-number(origin.z)
                order[#order+1] = {id=id, distance=dx*dx+dz*dz}
                seen[id] = true
            end
        end
    end
    table.sort(order, function(a,b)
        if a.distance == b.distance then return a.id > b.id end
        return a.distance > b.distance
    end)
    -- Preserve jobs already waiting in this run. Fresh spawns go behind them.
    for i=#order,1,-1 do table.insert(queue,1,order[i].id) end
    return #order
end
local function cancelCommand(n, name)
    if n:CheckCommandSingle(name, false) then n:RemoveCommand(name) end
end
local function tag(n, name)
    if not n:CheckCommandSingle(name, false) then n:AddCommandIfNotExist(name) end
end
local function markCorpse(n, map, busy)
    if not n or not n.IsValid or n.map ~= map or not n.IsCorpse or not n.IsDeath
        or n.IsLingering or n.InTomb or n.Hide or not n.AtG or n.IsSmartRace or n.IsPuppet
        or n.IsLingShou or not n.CanBeSlaughter or number(n.ID) == active
        or busy[number(n.ID)] or (n.CMDLock and n.CMDLock.IsLocked) then return end
    local haul = GameMain:GetMod("ACSCorpseHaul", true)
    if haul and haul.AutoSlaughter and (not haul:AutoSlaughter() or haul:ShouldHaul(map,n)) then return end
    local types = CS.XiaWorld.g_emNpcRaceType
    local kind = n.Race.RaceType
    if kind ~= types.Animal and kind ~= types.Monster then return end
    cancelCommand(n, "Hunting")
    tag(n, "Slaughter")
end
-- A public hunt can keep slaughtering after its Hunting marker disappears.
-- This reconciliation only observes those jobs and never assigns their worker.
local function jobMatches(job,match)
    local visited
    while job do
        if match(job) then return true end
        local parent=job.ParentJobID and number(job.ParentJobID)
        if not parent or parent<=0 then return false end
        visited=visited or {}
        if visited[parent] then return false end
        visited[parent]=true
        job=CS.XiaWorld.JobMgr.Instance:FindJobByID(parent)
    end
    return false
end
local function scanCorpses(map, list)
    if not list then return end
    local busy, corpses = {}, {}
    local function recordQuarry(job)
        local def=job.jobdef
        local name=def and def.Name
        local cmd=job.CMD
        if cmd and (name=="JobHunting" or name=="JobSlaughter"
            or cmd.CommandType=="Hunting" or cmd.CommandType=="Slaughter") then
            local target=cmd.OwnerThing
            if target and target.ID then busy[number(target.ID)]=true;return true end
        end
        return false
    end
    for i=0,number(list.Count)-1 do
        local n = list[i]
        if n and n.IsValid and n.map == map then
            if n.IsCorpse then
                corpses[#corpses+1] = n
            else
                jobMatches(n.JobEngine and n.JobEngine.CurJob, recordQuarry)
            end
        end
    end
    for _,corpse in ipairs(corpses) do markCorpse(corpse, map, busy) end
end
-- CurJob becomes JobFight during the native hunt. Its parent still owns the
-- quarry and appends the kill and slaughter toils before it exits.
local function assigned(job) return job.ID and number(job.ID)==jobId end
local function ownJob(worker)
    return jobId and jobMatches(worker and worker.JobEngine and worker.JobEngine.CurJob,assigned)
end
local needJobs = {
    JobEatFood=true, JobEatItem=true, JobEatItem2=true, JobEatPracticeFood=true,
    JobTakeRest=true, JobYSSleep=true, JobDrinkWater=true
}
local needCommands = {EatFood=true, EatItem=true, PracticeFood=true, TakeRest=true, DrinkWater=true}
local function needJob(job)
    local def, cmd = job.jobdef, job.CMD
    return (def and needJobs[def.Name]) or (cmd and needCommands[cmd.CommandType])
end
local function needOrderReady(worker, name)
    local cmd = worker:CheckCommandSingle(name, false)
    -- The native needs register these commands even when no meal or rest is due.
    return cmd and not cmd.ActDisable and not cmd.IsLocked and type(cmd.CheckCouldBeFind_Sec) == "function"
        and cmd:CheckCouldBeFind_Sec(worker, 0)
end
local function lowNeed(needs, kind)
    if not needs or kind == nil then return false end
    if type(needs.GetNeedLevel) == "function" then
        local level = needs:GetNeedLevel(kind)
        if level ~= nil then return number(level) >= 2 end
    end
    if type(needs.GetNeed) == "function" then
        local need = needs:GetNeed(kind)
        local value = need and (need.RealValue or need.Value)
        return value ~= nil and number(value) < 30
    end
    return false
end
local function needsBreak(worker)
    local kinds, flags = CS.XiaWorld.g_emNeedType, CS.XiaWorld.g_emNpcSpecailFlag
    local canEat = not worker.NoAutoEat
    local canSleep = not (flags and flags.FLAG_NOSLEEP and worker:HasSpecialFlag(flags.FLAG_NOSLEEP))
    local needs = worker.Needs
    if kinds then
        -- This also catches hunger or fatigue during a hunt's combat child,
        -- when the game may temporarily decline to offer meals or a bed.
        if canEat and lowNeed(needs, kinds.Food) then return true end
        if canSleep and lowNeed(needs, kinds.Rest) then return true end
    end
    return (canEat and needOrderReady(worker, "EatFood"))
        or (canSleep and needOrderReady(worker, "TakeRest"))
end
-- The stock mobile worker scripts revoke an order through Thing.RemoveCommand.
-- Some native callbacks throw after applying it; check the ID before retrying.
local function removeOrder(target,name,id)
    local cmd = target:CheckCommandSingle(name, false)
    if not cmd or number(cmd.ID) ~= id then return true end
    pcall(target.RemoveCommand,target,name)
    local remaining = target:CheckCommandSingle(name, false)
    return not remaining or number(remaining.ID) ~= id
end
local function releaseCommand(target)
    local cmd = target and target.IsValid and cmdName and target:CheckCommandSingle(cmdName, false)
    if cmd and number(cmd.ID) == cmdId then
        if adopted or cmd.IsLocked or cmd.OnlyWorkOn then
            cmd.ActDisable = false
        elseif not removeOrder(target,cmdName,cmdId) then
            return false
        end
    end
    cmdId, cmdName, adopted = nil, nil, nil
    return true
end
local function interruptAssignment(worker, reason, checkInterrupt)
    while ownJob(worker) do
        local engine = worker.JobEngine
        if checkInterrupt and not engine:CanInterruptJob() then return false end
        local prev = engine.CurJob
        pcall(engine.InterruptJob,engine,reason,false,false)
        if engine.CurJob == prev then
            -- Mobile stock scripts also use InterruptJob(reason). Re-read the
            -- job first: an interrupted child may already have returned to its parent.
            pcall(engine.InterruptJob,engine,reason)
            if engine.CurJob == prev then return false end
        end
    end
    jobId = nil
    return true
end
local function endAssignment()
    local mgr = manager()
    if not mgr then return false end
    local map=currentMap()
    local worker = map and owner and findNpc(map,owner)
    local target = map and active and findNpc(map,active)
    if not interruptAssignment(worker, "CancelHunt", false) then return false end
    return releaseCommand(target)
end
local function stop(text)
    queue, stopping, allTargets = {}, true, false
    local ok, done = pcall(endAssignment)
    if not ok or not done then
        if text then message("狩猎队列已停止，正在撤销当前工作。") end
        return
    end
    active, finished, owner, jobId, stopping = nil, false, nil, nil, false
    if text then message(text) end
end
local function assign(worker, target, action)
    local engine = worker.JobEngine
    if cmdName and action ~= cmdName and not releaseCommand(target) then
        stop("未能撤销上一项狩猎工作，已停止本轮。")
        return
    end
    local cmd = target:CheckCommandSingle(action, false)
    if cmd and (cmd.IsLocked or cmd.OnlyWorkOn or (cmd.ActDisable and number(cmd.ID) ~= cmdId)) then
        stop("这只动物已有其他工作，已结束本轮狩猎。")
        return
    end
    if not cmd or cmdId ~= number(cmd.ID) then
        adopted = cmd ~= nil
        cmd = cmd or target:AddCommandIfNotExist(action)
        assert(cmd, "游戏未接受"..action.."指令")
        cmdId, cmdName = number(cmd.ID), action
    end
    -- ActDisable excludes an order from public worker searches. JobBase uses
    -- Command.IsValid separately for the job explicitly assigned to this NPC.
    cmd.ActDisable = true
    assert(cmd.ActDisable, "无法将狩猎工作专属分配给选中弟子")
    if not worker.CanDoAction or not engine:CanInterruptJob() then return end
    if not cmd:CheckCouldBeFind_Sec(worker, 0) then
        stop("所选弟子目前无法到达目标或目标已被占用，本轮狩猎已结束。")
        return
    end
    local job = CS.XiaWorld.JobMgr.Instance:CreateJob("Job"..action, cmd)
    assert(job, "无法建立"..action.."工作")
    jobId = number(job.ID)
    engine:BeginJobImmediately(job)
    if not ownJob(worker) then stop("游戏未让所选弟子接取这项工作，请待弟子空闲后重试。") end
end
local function tick(map)
    if not owner then return end
    local worker = findNpc(map,owner)
    if not worker or not worker.IsValid or worker.map ~= map or worker.IsDeath or worker.IsPuppet
        or (worker.Camp ~= g_emFightCamp.Player and worker.OCamp ~= g_emFightCamp.Player) then
        stop("指定弟子已离开或无法继续狩猎，本轮已结束。")
        return
    end
    local n = active and findNpc(map,active)
    if active and finished then
        if n and n.IsValid and n.map == map then return end
        releaseCommand(nil)
        active, finished, jobId, n = nil, false, nil, nil
    elseif active and (not n or not n.IsValid or n.map ~= map) then
        stop("当前目标已离开或遗体已消失，未收到所选弟子的屠宰完成通知。")
        return
    end
    if not active and allTargets then refill(worker,map,npcs(map)) end
    while not active and #queue > 0 do
        local candidate = findNpc(map,table.remove(queue))
        if wildlife(candidate, map) then n, active = candidate, number(candidate.ID) end
    end
    if not active then stop("本轮狩猎和屠宰已完成。"); return end
    if n.BrAnimalData or n.IsLingShou or n.IsPuppet then
        stop("当前目标已被驯养，已结束本轮狩猎。")
        return
    end
    local engine = worker.JobEngine
    if not engine or worker.IsSleeping or jobMatches(engine.CurJob, needJob) then return end
    if needsBreak(worker) then
        -- Keep the current quarry out of public hunt, slaughter and hauling
        -- until this same disciple has finished their own meal or sleep.
        interruptAssignment(worker, "HuntNeedsBreak", true)
        return
    end
    cancelCommand(n, "TreatHim")
    cancelCommand(n, "MoveToBed")
    if ownJob(worker) then return end
    if n.IsDeath or n.IsCorpse then
        if n.CanBeSlaughter and n.IsCorpse and n.AtG and not n.InTomb then assign(worker, n, "Slaughter") end
    else
        assign(worker, n, "Hunting")
    end
end
local function start(n, selection)
    local map = currentMap()
    if not hunter(n, map) then message("请先点选一名本门弟子。"); return end
    if owner then
        if not selection and number(n.ID) == owner then stop("已取消本轮狩猎。")
        else message("已有狩猎安排。点原弟子的狩猎按钮可取消本轮。") end
        return
    end
    local added = refill(n,map,selection or npcs(map))
    if added == 0 then message("没有可加入狩猎的普通野生动物。"); return end
    owner, allTargets = number(n.ID), not selection
    local ok, err = pcall(tick, map)
    if not ok then stop("狩猎指令失败："..tostring(err))
    elseif owner then message("已为"..n:GetName().."安排 "..added.." 只。该弟子逐只狩猎并屠宰，再点其狩猎按钮可取消。") end
end
function hunt:All(n) start(n) end
function hunt:Batch(selection)
    local map=currentMap()
    if not map or not selection then return end
    local choices, actors, targets = {}, {}, {Count=0}
    for i=0,number(selection.Count)-1 do
        if wildlife(selection[i],map) then
            targets[targets.Count]=selection[i]
            targets.Count=targets.Count+1
        end
    end
    if targets.Count==0 then message("请先在地图上多选要狩猎的普通野生动物。");return end
    local list=npcs(map)
    for i=0,number(list.Count)-1 do
        local n=list[i]
        if hunter(n,map) then actors[#actors+1]=n;choices[#choices+1]=n:GetName() end
    end
    if #actors==0 then message("当前地图没有可狩猎的本门弟子。");return end
    local caption="为 "..targets.Count.." 只小动物指定猎手"
    local scroll=GameMain:GetMod("ACSMobileScrollMenu",true)
    if scroll then
        local rows={}
        for i,label in ipairs(choices) do rows[i]={label=label,actor=actors[i]} end
        local windows=GameMain:GetMod("Windows",true)
        local w=windows and windows:GetWindow("ModListWindow")
        if w and w.window and w.window.isShowing then w:Hide() end
        local ok,why=scroll:Show(hunt,{title=caption,rows=rows,searchable=true,
            active=function() return currentMap()==map end,
            choose=function(row)
                scroll:Close(hunt)
                if currentMap()==map then start(row.actor,targets) end
            end})
        if not ok then message(why or "无法打开猎手名单。") end
        return
    end
    world:ShowSelectBox(caption,choices,1,1,function(selected)
        if selected and number(selected.Count)>0 and currentMap()==map then
            start(actors[number(selected[0])+1],targets)
        end
    end)
end
function hunt:IsActiveQuarry(n)
    return active ~= nil and n and n.map == currentMap() and number(n.ID) == active
end
function hunt:Selected()
    local list = CS.XiaWorld.UILogicMode_Select.Instance.SelectThings
    self:All(list and number(list.Count) == 1 and list[0] or nil)
end
local function decorate(_, n)
    if not n or not n.IsValid then return end
    removeAction(n, "猎杀此动物")
    if hunter(n, currentMap()) then
        removeAction(n, title)
        addAction(n, title, "res/Sprs/ui/icon_hunt", "GameMain:GetMod('ACSWildHunt'):All(bind)",
            "由当前弟子逐只狩猎和屠宰，优先进食和睡觉，再点取消。", nil)
    end
end
local function slaughtered(_, worker, objs)
    local target = active and objs and objs[0]
    if worker and number(worker.ID) == owner and target and target.map == currentMap()
        and number(target.ID) == active then finished = true end
end
local function death() dirty = true end
function hunt:OnEnter()
    dirty, entered = true, true
    local events = GameMain:GetMod("_Event")
    events:RegisterEvent(g_emEvent.SelectNpc, decorate, self)
    events:RegisterEvent(g_emEvent.NpcDeath, death, self)
    events:RegisterEvent(g_emEvent.SlaughterFinished, slaughtered, self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and menu.register then
        menu:register("地图工具", title, function() self:Selected() end)
        menu:register("批量操作","批量狩猎选中动物",function()
            self:Batch(CS.XiaWorld.UILogicMode_Select.Instance.SelectThings)
        end)
    end
end
function hunt:OnStep(dt)
    if not entered then return end
    local haul = GameMain:GetMod("ACSCorpseHaul", true)
    local enabled = not haul or not haul.AutoSlaughter or haul:AutoSlaughter()
    if not enabled and not owner and not legacyTarget then dirty = true;return end
    local map = currentMap()
    local mgr = manager()
    if not map or not mgr or type(mgr.GetThingList) ~= "function" or not g_emThingType then return end
    tickTime, scanTime = tickTime+(dt or 0), scanTime+(dt or 0)
    local scanDue = dirty or scanTime >= (GameMain.ACSBackgroundInterval and GameMain.ACSBackgroundInterval(5) or 5)
    if legacyTarget and scanDue then
        -- 2.3 saved only the quarry. Retire its unclaimed public order and
        -- leave an already working native hunter to finish the original job.
        local old = mgr:FindThingByID(legacyTarget)
        local cmd = old and old.map == map and old:CheckCommandSingle("Hunting", false)
        if not cmd or cmd.IsLocked or cmd.OnlyWorkOn or removeOrder(old,"Hunting",number(cmd.ID)) then
            legacyTarget = nil
        end
    end
    if owner and tickTime >= 0.5 then
        tickTime = 0
        if stopping then stop()
        else
            local ok, err = pcall(tick, map)
            if not ok then stop("狩猎指令失败："..tostring(err)) end
        end
    end
    if not enabled and not legacyTarget then dirty = true end
    if scanDue and not enabled and legacyTarget then dirty, scanTime = false, 0 end
    if enabled and scanDue then
        dirty, scanTime = false, 0
        local ok, err = pcall(function() scanCorpses(map, npcs(map)) end)
        if not ok and not scanWarning then message("自动屠宰检查失败："..tostring(err)) end
        scanWarning = not ok
    end
end
function hunt:OnSave()
    return {owner=owner, active=active, queue=queue, finished=finished, jobId=jobId,
        cmdId=cmdId, cmdName=cmdName, adopted=adopted, legacyTarget=legacyTarget, stopping=stopping, allTargets=allTargets}
end
function hunt:OnLoad(data)
    data = type(data) == "table" and data or {}
    owner = tonumber(data.owner)
    stopping = owner and data.stopping == true
    allTargets = owner and data.allTargets ~= false
    queue = {}
    if owner then
        for _, id in ipairs(type(data.queue) == "table" and data.queue or {}) do
            if tonumber(id) then queue[#queue+1] = tonumber(id) end
        end
    end
    active, finished, jobId = owner and tonumber(data.active), data.finished == true, tonumber(data.jobId)
    cmdId, cmdName, adopted = tonumber(data.cmdId), data.cmdName, data.adopted == true
    legacyTarget = tonumber(data.legacyTarget) or (not owner and tonumber(data.active))
    dirty, scanTime, tickTime, scanWarning = true, 0, 0, false
end
function hunt:OnLeave()
    entered = false
    local events = GameMain:GetMod("_Event")
    events:UnRegisterEvent(g_emEvent.SelectNpc, self)
    events:UnRegisterEvent(g_emEvent.NpcDeath, self)
    events:UnRegisterEvent(g_emEvent.SlaughterFinished, self)
    self:OnLoad(nil)
end
