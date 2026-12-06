local transport = GameMain:GetMod("ACSCorpseTransport")
local reserved = {"MoveNpc", "Hunting", "Slaughter", "SlaughterBoss", "BuryMe", "Seach", "MoveToBed"}

local function number(value)
    if type(value) == "number" then return value end
    if value ~= nil then return Lib.ToNumber(value) end
end

local function held(npc)
    return npc:HasSpecialFlag(CS.XiaWorld.g_emNpcSpecailFlag.FLAG_BEPICK)
end

local function atCell(npc, key)
    return npc.AtG and not held(npc) and number(npc.Key) == key
end

function transport:Classify(map, npc)
    if not map or not npc or not npc.IsValid or npc.map ~= map or npc.Hide or not npc.AtG
        or npc.Actable==false or npc.InTomb then return end
    if npc.IsCorpse and npc.IsDeath then return not held(npc) and "corpse" or nil end
    if not npc.IsSmartRace or npc.IsPlayerThing or npc.CanDoActionNoMagic then return end
    local camp = g_emFightCamp
    if npc.OCamp == camp.Player or (npc.Camp ~= camp.Enemy
        and not (npc.Camp == camp.None and npc.OCamp == camp.Enemy)) then return end
    if held(npc) then return end
    if npc.IsLingering then return "dying" end
    if not npc.IsDeath and (npc:CheckHealthState(g_emNpcHealthState.Coma) or npc:CheckHealthState(g_emNpcHealthState.Downed)) then
        return "unconscious"
    end
end

local function command(npc)
    return npc:CheckCommandSingle("MoveNpc", true)
end

local function jobInChain(worker, test)
    local job = worker and worker.JobEngine and worker.JobEngine.CurJob
    local mgr = CS.XiaWorld.JobMgr and CS.XiaWorld.JobMgr.Instance
    local seen = {}
    while job do
        if test(job) then return job end
        local parent = number(job.ParentJobID)
        if not parent or parent <= 0 or seen[parent] or not mgr or not mgr.FindJobByID then break end
        seen[parent] = true
        job = mgr:FindJobByID(parent)
    end
end

function transport:IsWorkerHauling(worker)
    if not worker then return false end
    if worker.NpcInHand then return true end
    return jobInChain(worker, function(job)
        local def, cmd = job.jobdef, job.CMD
        local name = def and def.Name
        return name == "JobMoveNpc" or name == "JobCarryToBed" or name == "JobLsCarryToBed"
            or (cmd and (cmd.CommandType == "MoveNpc" or cmd.CommandType == "MoveToBed"))
    end) ~= nil
end

function transport:CanDispatch(map, worker)
    local camp = g_emFightCamp
    if not worker or not worker.IsValid or worker.map ~= map or not worker.AtG or not worker.CanDoAction
        or not worker.IsSmartRace or worker.IsPuppet or worker.IsVistor or worker.IsRent
        or worker.IsDeath or worker.IsPart or worker.InZhen or worker.Camp ~= camp.Player or not worker.JobEngine
        or self:IsWorkerHauling(worker) then return false end
    local kinds = CS.XiaWorld.g_emBehaviourWorkKind
    return not kinds or kinds.Carry == nil or not worker.JobEngine.CheckBehaviourEnable
        or worker.JobEngine:CheckBehaviourEnable(kinds.Carry)
end

local function activeJob(worker, id)
    return jobInChain(worker, function(job)
        local cmd = job.CMD
        return cmd and number(cmd.ID) == id
    end)
end

-- MoveNpc is a public Carry order. The native job locks and carries this
-- exact NPC, walks to the exact cell (OnPos), and puts it down on interruption.
function transport:TryAssign(map, npc, key, kind)
    key = number(key)
    if self:Classify(map,npc) ~= (kind or "corpse") then return false, "目标状态已改变。" end
    local destination, why = GameMain:GetMod("ACSCorpseDestination"):Resolve(map,key,npc)
    if destination == nil then return false, why end
    if atCell(npc, destination) then return false, "目标已经在指定地点。" end
    if (npc.CMDLock and npc.CMDLock.IsLocked) or (npc.Lock and npc.Lock.IsLocked) then
        return false, "目标已被其他工作占用。"
    end
    for _,name in ipairs(reserved) do
        if npc:CheckCommandSingle(name, true) then return false, "目标已有待办工作。" end
    end
    local care = GameMain:GetMod("ACSCorpseCare",true)
    if care and care.IsNurtureTarget and care:IsNurtureTarget(map,npc) then return false, "遗体已安排蕴养。" end
    -- The native initializer unboxes object[0] as System.Int32. A plain Lua
    -- number is boxed as a different numeric type on some mobile runtimes.
    local ok = pcall(function() npc:AddCommand("MoveNpc", CS.XLua.Cast.Int32(destination)) end)
    local cmd = command(npc)
    if cmd and number(cmd.GridKey) == destination and number(cmd.ID) then
        return true, number(cmd.ID)
    end
    return false, ok and "游戏未登记指定地点的搬运任务。" or "当前版本未能登记原生搬运任务。"
end

function transport:Status(map, npc, key, id, worker)
    if not npc or not npc.IsValid or npc.map ~= map then return "gone" end
    local cmd, job = command(npc), activeJob(worker,id)
    key,id=number(key),number(id)
    local exact = cmd and number(cmd.ID)==id and number(cmd.GridKey)==key
    if held(npc) then return "carrying",job,(exact or job~=nil) end
    if cmd and not exact then return "released" end
    if (cmd and (cmd.IsLocked or cmd.OnlyWorkOn)) or job then
        return "carrying",job
    end
    if atCell(npc,key) then return "arrived" end
    return cmd and "queued" or "released"
end

function transport:CancelQueued(map, npc, key, id, worker)
    local status = self:Status(map,npc,key,id,worker)
    if status == "carrying" then return false end
    if status ~= "queued" and status ~= "arrived" then return true end
    local cmd = command(npc)
    if not cmd or number(cmd.ID)~=number(id) or number(cmd.GridKey)~=number(key) then return true end
    pcall(npc.RemoveCommand,npc,"MoveNpc")
    local remaining = command(npc)
    return not remaining or number(remaining.ID)~=number(id)
end

function transport:UsePriorityQueue()
    local mgr = CS.XiaWorld.JobMgr and CS.XiaWorld.JobMgr.Instance
    return mgr and type(mgr.CreateJob) == "function"
end

function transport:ReservePriority(map, npc, key, id)
    if self:Status(map,npc,key,id) ~= "queued" then return false end
    local cmd = command(npc)
    if cmd.ActDisable then return true end
    -- Keep automation-owned jobs out of the game's unordered public search.
    -- Native CheckCouldBeFind_Sec and the explicit worker job work on this command.
    local ok = pcall(function() cmd.ActDisable = true end)
    return ok and cmd.ActDisable == true
end

function transport:CanReach(map, worker, key)
    local modes = CS.XiaWorld.g_emPathEndMode
    if not map.CheckPath or not modes then return true end
    local ok, path = pcall(map.CheckPath,map,worker,key,modes.OnPos,false,true,false)
    return ok and (number(path) or 0)>0
end

function transport:TryDispatch(map, npc, key, id, kind, worker)
    if not self:CanDispatch(map, worker) or self:Classify(map,npc) ~= kind
        or self:Status(map,npc,key,id) ~= "queued"
        or (npc.Lock and npc.Lock.IsLocked) or (npc.CMDLock and npc.CMDLock.IsLocked) then return false end
    local cmd, engine = command(npc), worker.JobEngine
    if not cmd.ActDisable or not cmd.CheckCouldBeFind_Sec then return false end
    local checked, reachable = pcall(cmd.CheckCouldBeFind_Sec,cmd,worker,0)
    if not checked or not reachable or not self:CanReach(map,worker,key) then return false end
    local mgr = CS.XiaWorld.JobMgr.Instance
    local make, job = pcall(mgr.CreateJob,mgr,"JobMoveNpc",cmd)
    if not make or not job then return false end
    local previous = engine.CurJob
    if previous then
        -- The feature explicitly takes priority over ordinary jobs and needs.
        -- Leave another native NPC carry alone and let native interruption unwind other toils.
        local ok = pcall(engine.InterruptJob,engine,"PriorityMoveNpc",false,false)
        if not ok and engine.CurJob == previous and engine:CanInterruptJob() then
            pcall(engine.InterruptJob,engine,"PriorityMoveNpc")
        end
        if engine.CurJob then return false end
    end
    if not self:CanDispatch(map,worker) or self:Classify(map,npc) ~= kind
        or self:Status(map,npc,key,id) ~= "queued"
        or (npc.Lock and npc.Lock.IsLocked) or (npc.CMDLock and npc.CMDLock.IsLocked) then return false end
    pcall(engine.BeginJobImmediately,engine,job)
    -- A native callback may fail after assigning the job. Inspect the exact command
    -- held by the worker before allowing another carrier to try.
    local active = activeJob(worker,id)
    return active ~= nil,active
end
