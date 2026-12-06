local execution=GameMain:GetMod("ACSInauspiciousExecution")
local title="自动幽珀／劫灰"
local jobName="ACSMobileInauspiciousExecution"
local modes={you="幽珀",ash="劫灰"}
local enabled,selectedMode,workerId=false,"you",nil
local pending,elapsed,retry={},0,0
local registered

local function integer(value)
    if type(value)=="table" or type(value)=="userdata" then value=Lib.ToNumber(value) end
    local n=tonumber(value)
    if n and n>=0 and n<=2147483647 and n%1==0 then return n end
end

local function currentMap()
    local e=CS.XiaWorld
    local w=e.World.Instance
    if w and not GameMain:IsLoading() and (w.GameMode==e.g_emGameMode.Normal or w.GameMode==e.g_emGameMode.HardCore) then
        return w.map
    end
end

local function find(id)
    return CS.XiaWorld.ThingMgr.Instance:FindThingByID(id)
end

local function actorOnMap(actor,map)
    return actor and actor.map==map and actor.AtG and actor.IsValid and actor.IsAlive and not actor.IsDeath
        and actor.IsSmartRace and actor.IsPlayerThing and not actor.IsPuppet and not actor.IsRent and not actor.IsVistor
        and actor.JobEngine
end

local function roomFor(npc,map,key)
    if not npc or npc.map~=map or not npc.IsValid or npc.ThingType~=g_emThingType.Npc or not npc.AtG
        or npc.Hide or npc.InTomb or npc.IsPuppet or npc.IsZombie or npc.NoDeathDrop or npc.IsPlayerThing
        or npc.IsDeath or npc.IsCorpse or npc.IsLingering or npc.CanDoActionNoMagic or npc.CanDoAction
        or npc.Camp~=g_emFightCamp.Enemy or npc.OCamp~=g_emFightCamp.Enemy
        or not (npc:CheckHealthState(g_emNpcHealthState.Coma) or npc:CheckHealthState(g_emNpcHealthState.Downed))
        or integer(npc.Key)~=key then return end
    local e=CS.XiaWorld
    local flags=e.g_emNpcSpecailFlag
    if npc:HasSpecialFlag(flags.FLAG_BEPICK) or not npc.Race or npc.Race.RaceType~=e.g_emNpcRaceType.Wisdom then return end
    local room=e.AreaMgr.Instance:CheckArea(key,"Room")
    if not room or room.FengShui~=e.g_emFengshuiRank.Worst then return end
    local properties=npc.PropertyMgr
    if not npc.FightBody or not properties or not properties.BodyData or type(properties.BodyData.Kill)~="function" then return end
    if selectedMode=="ash" then
        local penalty=properties.Practice and properties.Practice:GetPenalty()
        if penalty==nil or Lib.ToNumber(penalty)<1 then return end
    elseif flags.FLAG_DROPSOULCRYSTAL and npc:HasSpecialFlag(flags.FLAG_DROPSOULCRYSTAL) then return end
    return room
end

local function checkTarget(map,order)
    if not enabled or not map or not order then return end
    local npc=find(order.id)
    local room=roomFor(npc,map,order.key)
    if room and integer(room.ID)==order.room then return npc,room end
end

function execution:OnHaulArrival(map,npc,kind)
    if not enabled or not workerId or kind~="unconscious" or map~=currentMap() or not npc then return end
    local id,key=integer(npc.ID),integer(npc.Key)
    if id==nil or key==nil then return end
    local room=roomFor(npc,map,key)
    local roomId=room and integer(room.ID)
    if roomId==nil then return end
    for _,order in ipairs(pending) do if order.id==id then return end end
    pending[#pending+1]={id=id,key=key,room=roomId}
end

function execution:IsExecutionTarget(map,npc)
    if not enabled or map~=currentMap() or not npc then return false end
    local id=integer(npc.ID)
    for _,order in ipairs(pending) do
        if order.id==id then return checkTarget(map,order)==npc end
    end
    return false
end

local function busyWithHaul(map,actor)
    local haul=GameMain:GetMod("ACSCorpseHaul",true)
    return haul and haul.IsWorkerHauling and haul:IsWorkerHauling(map,actor)
end

local function jobContext(task)
    local map,actor,order=currentMap(),task.Worker,pending[1]
    if not map or not actorOnMap(actor,map) or integer(actor.ID)~=workerId or not actor.CanDoAction
        or not order or order.jobId==nil or order.jobId~=integer(task.bind.ID)
        or busyWithHaul(map,actor) then return end
    local target,room=checkTarget(map,order)
    if target then return actor,target,order,room end
end

local function killWithGame(actor,target)
    local hit,cause=target.FightBody.LastHit,target.DieCause
    local id=integer(actor.ID)
    local description="被"..actor:GetName().."击杀"
    local ok,why=pcall(function()
        target.FightBody.LastHit=id
        target.DieCause=description
        -- Matches JobKill's native death call and the game's normal loot path.
        target.PropertyMgr.BodyData:Kill(nil,false,false)
    end)
    if target.IsDeath or target.IsCorpse or target.IsLingering then return true end
    if target.FightBody.LastHit==id then target.FightBody.LastHit=hit end
    if target.DieCause==description then target.DieCause=cause end
    if not ok then print("[ACSInauspiciousExecution] "..tostring(why)) end
    return false
end

local function registerJob()
    if registered then return true end
    local helper=GameMain:GetMod("JobHelper",true)
    if not helper or not helper.GetJob or not helper.tbJobBase then return false end
    local job=helper:GetJob(jobName,true)
    function job:FirstToil()
        local actor,_,order=jobContext(self)
        if actor then return self:MoveTo(order.key,"前往大凶房","到达","复核") end
    end
    function job:ToilFinish(name)
        local actor,_,order=jobContext(self)
        if not actor or integer(actor.Key)~=order.key then return end
        if name=="到达" then
            self:AddToil(self:Idle(1.1,"处置敌对昏迷者","kszdpugong4","准备","复核"))
        elseif name=="准备" then
            self:AddToil(self:AddLuaStep("处置敌对昏迷者","执行","执行"))
        end
    end
    function job:JobStep(_,_,step)
        local actor,target,order,room=jobContext(self)
        if not actor then return -1 end
        if step~="执行" then return 0 end
        if integer(actor.Key)~=order.key or target.AtRoom~=room then return -1 end
        -- Consume the arrival once, even if native protection prevented death.
        table.remove(pending,1)
        return killWithGame(actor,target) and 1 or -1
    end
    function job:JobLeave()
        local order=pending[1]
        if order and order.jobId==integer(self.bind.ID) then
            order.jobId=nil
            retry=4
        end
    end
    registered=true
    return true
end

local restJobs={JobEatFood=true,JobEatItem=true,JobEatPracticeFood=true,JobDrinkWater=true,
    JobTakeRest=true,JobYSSleep=true,JobMoveNpc=true,JobCarryToBed=true}
local function dispatch(map,actor,order)
    if not actor.CanDoAction or actor.IsSleeping or actor.IsPart or actor.InZhen or busyWithHaul(map,actor)
        or (actor.FightBody and actor.FightBody.IsFighting) then return end
    local engine=actor.JobEngine
    local active=engine.CurJob
    if active and order.jobId==integer(active.ID) then return end
    if active then
        local job=active
        local seen={}
        while job do
            if job.jobdef and restJobs[job.jobdef.Name] then return end
            local parent=integer(job.ParentJobID)
            if not parent or parent==0 or seen[parent] then break end
            seen[parent]=true
            job=CS.XiaWorld.JobMgr.Instance:FindJobByID(parent)
        end
        if not engine:CanInterruptJob() or not checkTarget(map,order) then return end
        engine:InterruptJob("AutoRoomExecution",true,false)
        if engine.CurJob then return end
    end
    if not checkTarget(map,order) or busyWithHaul(map,actor) then return end
    local job=CS.XiaWorld.JobMgr.Instance:CreateJob("JobLua",nil,jobName)
    order.jobId=job and integer(job.ID)
    if not order.jobId then return end
    engine:BeginJobImmediately(job)
    if engine.CurJob~=job then order.jobId=nil;retry=4 end
end

function execution:OnStep(dt)
    if not enabled or not pending[1] then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<0.5 then return end
    retry=math.max(0,retry-elapsed)
    elapsed=0
    local map=currentMap()
    if not map then return end
    local order=pending[1]
    if not checkTarget(map,order) then table.remove(pending,1);return end
    local actor=find(workerId)
    if retry>0 or not actorOnMap(actor,map) or not registerJob() then return end
    local ok,why=pcall(dispatch,map,actor,order)
    if not ok then
        retry=4
        print("[ACSInauspiciousExecution] "..tostring(why))
    end
end

function execution:Open(back)
    local map=currentMap()
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if not map or not menu then return end
    local function active() return currentMap()==map end
    local function show()
        local actor=workerId and find(workerId)
        local rows={}
        local list=map.Things:GetNpcsLua(nil)
        for i=0,integer(list.Count)-1 do
            local n=list[i]
            if actorOnMap(n,map) then
                local id=integer(n.ID)
                rows[#rows+1]={id=id,label=n:GetName(),selected=id==workerId}
            end
        end
        local query,offset=menu:Position(execution)
        menu:Show(execution,{title=title,rows=rows,searchable=true,searchPrompt="搜索执行弟子",query=query,offset=offset,
            active=active,back=back,notice=(actor and actor:GetName() or "请选择执行弟子").." · "..modes[selectedMode]..
                " · 仅处理送到大凶房的敌对昏迷者",
            choose=function(row)
                if not active() or not actorOnMap(find(row.id),map) then return end
                if workerId~=row.id then
                    workerId=row.id
                    for _,order in ipairs(pending) do order.jobId=nil end
                    retry=0
                end
                show()
            end,
            actions={
                {label=enabled and "关闭自动处置" or "开启自动处置",run=function()
                    if not active() then return end
                    if not enabled and not actorOnMap(workerId and find(workerId),map) then
                        world:ShowMsgBox("请先点击一名执行弟子。",title);return
                    end
                    enabled=not enabled
                    if not enabled then pending={} end
                    show()
                end},
                {label="采集幽珀",run=function()
                    if active() and selectedMode~="you" then selectedMode,pending="you",{};show() end
                end},
                {label="采集劫灰",run=function()
                    if active() and selectedMode~="ash" then selectedMode,pending="ash",{};show() end
                end}
            }})
    end
    show()
end

function execution:OnEnter() registerJob() end
function execution:OnSave() return {enabled=enabled,mode=selectedMode,worker=workerId,orders=pending} end
function execution:OnLoad(data)
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if menu then menu:Close(self) end
    enabled,selectedMode,workerId=false,"you",nil
    pending,elapsed,retry={},0,0
    if type(data)~="table" then return end
    workerId=integer(data.worker)
    enabled=data.enabled==true and workerId~=nil
    selectedMode=modes[data.mode] and data.mode or "you"
    if not enabled or type(data.orders)~="table" then return end
    local seen={}
    for _,value in ipairs(data.orders) do
        if type(value)=="table" then
            local id,key,room=integer(value.id),integer(value.key),integer(value.room)
            if id and key and room and not seen[id] then
                seen[id]=true
                pending[#pending+1]={id=id,key=key,room=room,jobId=integer(value.jobId)}
            end
        end
    end
    registerJob()
end
function execution:OnLeave() self:OnLoad(nil) end
function execution:NeedSyncData() return true end
function execution:OnSyncSave() return self:OnSave() end
function execution:OnSyncLoad(data) self:OnLoad(data) end
