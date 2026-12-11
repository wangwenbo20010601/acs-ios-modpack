local mod = GameMain:GetMod("ACSMobileBatchCombat")
local title = "批量击杀"
local orders, elapsed = {}, 0
local button, host, started, nextCheck
local shownMap, shownActors, shownTargets
local session

local function number(value)
    if value ~= nil then return type(value) == "number" and value or Lib.ToNumber(value) end
end

local function currentMap()
    local engine = CS.XiaWorld
    local world = engine.World.Instance
    if world and (world.GameMode == engine.g_emGameMode.Normal or world.GameMode == engine.g_emGameMode.HardCore) then
        return world.map
    end
end

local function localNpc(n, map)
    return n and n.IsValid and n.AtG and n.map == map and n.ThingType == g_emThingType.Npc and not n.IsDeath
end

local function fighter(n, map)
    return localNpc(n, map) and n.IsPlayerThing and n.IsAlive and n.IsSmartRace and not n.IsPuppet
        and not n.IsVistor and not n.IsRent and n.FightBody and n.JobEngine
end

local function visibleTarget(n, map)
    if not localNpc(n, map) or n.IsPlayerThing or n.IsAlly or n.IsCorpse or n.Hide or n.InDark then return false end
    if n.IsLingShou then
        local mgr = CS.XiaWorld.LingShouMgr
        local native = mgr and mgr.Instance
        if native then
            local ok, registered = pcall(function()
                if native.runningLs == n then return true end
                local pets = native.SortedRunningLss
                return pets and pets:Contains(n)
            end)
            if ok and registered then return false end
        end
    end
    return true
end

local function beastRoot(n)
    return not n.IsPart and (n.IsLingShou or n.IsBoss)
end

local function beastCanFight(n)
    if n.IsVistor or n.IsRent or not n.FightBody or n.IsSelectAble == false then return false end
    local race = n.Race
    if race and number(race.NoFight) == 1 then return false end
    local flags = CS.XiaWorld.g_emNpcSpecailFlag
    return not (flags and flags.FLAG_GODMODE and n.HasSpecialFlag and n:HasSpecialFlag(flags.FLAG_GODMODE))
end

local function enemy(n, map)
    return visibleTarget(n, map) and n.IsEnemyThing and (not beastRoot(n) or beastCanFight(n))
end

local function beastTarget(n, map)
    return visibleTarget(n, map) and beastRoot(n) and beastCanFight(n)
end

local function combatTarget(n, map)
    if not visibleTarget(n, map) then return false end
    -- Wild bosses may be explicitly targeted before they enter the enemy camp.
    if beastRoot(n) then return beastCanFight(n) end
    return n.IsEnemyThing
end

local function incapacitated(n, map)
    if not n or not n.IsValid or n.map ~= map or n.IsDeath or n.IsCorpse
        or n.CanDoActionNoMagic then return false end
    local state = CS.XiaWorld.g_emNpcHealthState
    return n.IsLingering or n:CheckHealthState(state.Coma) or n:CheckHealthState(state.Downed)
end

local function find(id)
    return CS.XiaWorld.ThingMgr.Instance:FindThingByID(id)
end

local function wholeTarget(n, map)
    if visibleTarget(n, map) and n.IsBoss and n.IsPart then
        local parentId = number(n.ParentID)
        local parent = parentId and find(parentId)
        -- The roster lists the body, while a map tap can select a limb.
        if beastTarget(parent, map) then return parent end
    end
    return n
end

local function selectable()
    local map = currentMap()
    if not map then return end
    local e = CS.XiaWorld
    local mode = e.UILogicMode_Select.Instance
    if not mode or e.UILogicMgr.Instance:GetCurMode() ~= mode then return end
    local list = mode.SelectThings
    local count = list and number(list.Count) or 0
    local actors, targets, seen = {}, {}, {}
    local function add(n)
        n = wholeTarget(n, map)
        local id = n and number(n.ID)
        if not id or seen[id] then return end
        seen[id] = true
        if fighter(n, map) then actors[#actors + 1] = id
        elseif combatTarget(n, map) then targets[#targets + 1] = id end
    end
    if count == 0 then
        add(mode.CurSelectThing)
    else
        for i = 0, count - 1 do add(list[i]) end
    end
    if #actors == 0 and #targets == 0 then return end
    table.sort(actors)
    table.sort(targets)
    return map, actors, targets
end

local function listNpcs(map, predicate)
    local rows = {}
    local list = map.Things:GetNpcsLua(nil)
    for i = 0, number(list.Count) - 1 do
        local n = list[i]
        if predicate(n, map) then rows[#rows + 1] = n end
    end
    table.sort(rows, function(a, b) return number(a.ID) < number(b.ID) end)
    return rows
end

local function message(text)
    world:ShowMsgBox(text, title)
end

local function waitingMessage(text)
    if WorldLua and WorldLua.AddMsg and pcall(WorldLua.AddMsg, WorldLua, text) then return end
    message(text)
end

local function groupFor(id)
    for _, order in ipairs(orders) do
        for _, member in ipairs(order.members) do
            if member.id == id then return order end
        end
    end
end

local function restorePolicy(member)
    if not member.policy then return end
    local actor = find(member.id)
    local body = actor and actor.IsValid and actor.FightBody
    if body then
        if body.AutoNext == false and type(member.policy.auto) == "boolean" then body.AutoNext = member.policy.auto end
        if body.MustAutoNext == false and type(member.policy.must) == "boolean" then body.MustAutoNext = member.policy.must end
        if member.policy.attack ~= nil and number(actor.AtkMode) == 0 then actor.AtkMode = member.policy.attack end
    end
    member.policy = nil
end

local function holdTarget(member, actor, nonlethal)
    local body = actor.FightBody
    if not member.policy then
        member.policy = {auto = body.AutoNext, must = body.MustAutoNext}
    end
    if nonlethal then
        if member.policy.attack == nil then member.policy.attack = number(actor.AtkMode) end
        actor.AtkMode = 0
    end
    if member.policy.auto ~= nil then body.AutoNext = false end
    if member.policy.must ~= nil then body.MustAutoNext = false end
end

local function targetChanged(body, id)
    local target = body.Target
    return body.IsFighting and target and target.IsValid and not target.IsDeath and number(target.ID) ~= id
end

local function inFight(actor, id, finishing)
    if not id then return false end
    local body = actor.FightBody
    return (finishing and number(actor.KillNpc) == id)
        or (body.IsFighting and body.Target and number(body.Target.ID) == id)
end

local protectedJobs = {
    JobEatFood = true, JobDrinkWater = true, JobTakeRest = true, JobEatItem = true,
    JobEatPracticeFood = true, JobMoveToBed = true, JobYSSleep = true, JobWaitHelp = true,
    JobTreatHim = true, JobCarryToBed = true, JobLsCarryToBed = true, JobMoveNpc = true, JobFeedHim = true,
    JobBrokenNeck = true, JobToHumanThunder = true, JobLeaveMap = true
}

local combatJobs = {
    JobFight = true, JobFighting = true, JobFightDriver = true, JobBodyFighting = true,
    JobZhenFighting = true, JobKill = true
}

local function jobName(job)
    local def = job and job.jobdef
    return def and def.Name
end

local function stopAttack(order, map, id)
    for _, member in ipairs(order.members) do
        local actor = (member.sent or order.resuming) and find(member.id)
        if fighter(actor, map) then
            local body, engine = actor.FightBody, actor.JobEngine
            local matching = body.Target and number(body.Target.ID) == id
            local finishing = number(actor.KillNpc) == id
            if finishing then actor.KillNpc = 0 end
            local job = jobName(engine.CurJob)
            if (matching and combatJobs[job]) or (finishing and job == "JobKill") then
                local ok = pcall(engine.InterruptJob, engine, "batch capture complete", true, false)
                if not ok then pcall(engine.InterruptJob, engine, "batch capture complete") end
            end
            if body.Target and number(body.Target.ID) == id then body:SetTarget(nil) end
        end
    end
end

local function otherCombat(actor, id)
    local body = actor.FightBody
    if targetChanged(body, id) then return true end
    if not body.IsFighting and not combatJobs[jobName(actor.JobEngine.CurJob)] then return false end
    local kill = number(actor.KillNpc)
    if kill and kill ~= 0 and kill ~= id then
        local target = find(kill)
        return target and target.IsValid and not target.IsDeath
    end
end

local function busyReason(actor, id, alreadyFighting)
    if not actor.CanDoAction then return "有弟子暂时无法行动" end
    if actor.NpcInHand then return "有弟子正在搬运人物" end
    if actor.IsPart or actor.InZhen then return "有弟子正在阵法中" end
    if otherCombat(actor, id) then return "有弟子正在与其他敌人交战" end
    local engine = actor.JobEngine
    if not engine:CanInterruptJob() then return "有弟子正在执行受保护的工作" end
    local job, seen = engine.CurJob, {}
    while job do
        local name = jobName(job)
        if protectedJobs[name] then return "有弟子正在用餐、休息或处理其他紧急事务" end
        if combatJobs[name] and not alreadyFighting then return "有弟子尚未结束原生战斗" end
        local parent = number(job.ParentJobID)
        if not parent or parent <= 0 or seen[parent] then break end
        seen[parent] = true
        job = CS.XiaWorld.JobMgr.Instance:FindJobByID(parent)
    end
end

local function nativeStarted(actor, target, before)
    local id = number(target.ID)
    local body, job = actor.FightBody, actor.JobEngine.CurJob
    local targetMatches = body.Target and number(body.Target.ID) == id
    if body.IsFighting and targetMatches then return true end
    return job and job ~= before and combatJobs[jobName(job)]
        and (targetMatches or number(actor.KillNpc) == id)
end

local function begin(member, actor, target, id, alreadyFighting, lethal)
    local body, engine = actor.FightBody, actor.JobEngine
    local map = actor.map
    local previous = engine.CurJob
    -- Explicit commands take precedence over routine work. Use the game's
    -- checked interruption so parent jobs and their locks can unwind safely.
    if previous and not alreadyFighting then
        local ok, why = pcall(engine.InterruptJob, engine, "start new fight", true, false)
        if not ok and engine.CurJob == previous then
            -- The stock mobile scripts also use the one-argument overload,
            -- which defaults to checking interruptibility and preserving failure.
            ok, why = pcall(engine.InterruptJob, engine, "start new fight")
        end
        if not ok and engine.CurJob == previous then
            print("[ACSMobileBatchCombat] " .. tostring(why))
            return false, "当前版本无法中断弟子的工作", true
        end
        if engine.CurJob then return false, "有弟子正在结束当前工作" end
    end
    local before = engine.CurJob
    if not fighter(actor, map) or not combatTarget(target, map) then
        return false, "弟子或目标已离开当前战斗", true
    end
    local oldRunAway, oldTarget, oldKill = body.RunAway, body.Target, actor.KillNpc
    local oldPolicy = {auto = body.AutoNext, must = body.MustAutoNext}
    local attack = actor.GroupHatred == false and actor.FightWith or actor.FightWithOnly
    if not attack then return false, "当前版本没有可用的原生攻击入口", true end
    body.RunAway = 0
    if not lethal then
        oldPolicy.attack = number(actor.AtkMode)
        actor.AtkMode = 0
    end
    local ok, why = pcall(attack, actor, target, lethal, false)
    local accepted = nativeStarted(actor, target, before)
    if accepted then
        member.policy = member.policy or oldPolicy
        if not lethal and member.policy.attack == nil then member.policy.attack = oldPolicy.attack end
        holdTarget(member, actor, not lethal)
        member.sent = true
        return true
    end
    -- A rejected native request may set these fields before checking whether
    -- the fighter can actually start its job. Do not leave that partial order.
    if not body.IsFighting and engine.CurJob == before then
        if body.Target == target and body.SetTarget then body:SetTarget(oldTarget) end
        if number(actor.KillNpc) == id and oldKill ~= nil then actor.KillNpc = oldKill end
        if number(body.RunAway) == 0 and oldRunAway ~= nil then body.RunAway = oldRunAway end
    end
    if not lethal and oldPolicy.attack ~= nil and number(actor.AtkMode) == 0 then actor.AtkMode = oldPolicy.attack end
    if not ok then print("[ACSMobileBatchCombat] " .. tostring(why)) end
    return false, "原生战斗没有接取该目标", true
end

local function activeMembers(order, map)
    local available, remaining = {}, {}
    for _, member in ipairs(order.members) do
        local actor = find(member.id)
        if fighter(actor, map) and not (member.sent and
            (otherCombat(actor, order.current) or (number(actor.FightBody.RunAway) or 0) > 0)) then
            remaining[#remaining + 1] = member
            available[member.id] = actor
        else
            restorePolicy(member)
        end
    end
    order.members = remaining
    return available
end

local function currentTarget(order, map)
    if order.current then
        local target = find(order.current)
        local captured = not order.lethal and (order.knockedOut == order.current or incapacitated(target, map))
        if not captured then
            if combatTarget(target, map) then return target end
            if target and target.IsValid and target.map == map and not target.IsDeath and not target.IsCorpse then
                stopAttack(order, map, order.current)
                return nil, "当前目标已无法继续攻击，已停止后续安排。"
            end
        else
            stopAttack(order, map, order.current)
        end
        table.remove(order.targets, 1)
        order.current, order.executor, order.interrupted, order.knockedOut = nil, nil, nil, nil
        order.waitTime, order.waitNotice = nil, nil
        for _, member in ipairs(order.members) do member.sent, member.rejected = nil, nil end
    end
    while order.targets[1] do
        local target = find(order.targets[1])
        if combatTarget(target, map) and (order.lethal or not incapacitated(target, map)) then return target end
        table.remove(order.targets, 1)
    end
    return nil, order.lethal and "本轮批量击杀已结束。" or "本轮批量击倒已结束。"
end

local function fight(order, available, target, id)
    if not order.lethal and not target.CanDoAction then return nil, "目标暂时无法行动" end
    local finishing = order.lethal and not target.CanDoAction
    if not finishing then order.executor = nil end
    local working, waiting, rejected
    local finishedBy = order.executor and available[order.executor]
    local executing = finishedBy and inFight(finishedBy, id, finishing)
    if not executing then order.executor = nil end
    if finishing and not order.executor then
        for _, member in ipairs(order.members) do
            if member.sent and number(available[member.id].KillNpc) == id then
                order.executor = member.id
                break
            end
        end
    end
    for _, member in ipairs(order.members) do
        local actor = available[member.id]
        local active = inFight(actor, id, finishing and member.sent)
        if not order.lethal and not member.sent and number(actor.KillNpc) == id then
            waiting = "有弟子已接到单独的击杀指令"
        elseif not finishing and active then
            if not member.sent or not order.lethal then holdTarget(member, actor, not order.lethal) end
            member.sent = true
            order.current, working = id, true
        elseif finishing and order.executor == member.id then
            order.current, working = id, true
        elseif (not finishing and not member.sent) or (finishing and not order.executor) then
            if member.rejected then
                rejected = member.rejected
            else
                local reason = busyReason(actor, id, active)
                if reason then
                    waiting = reason
                else
                    local accepted, note, failed = begin(member, actor, target, id, active, order.lethal)
                    if accepted then
                        order.current, working = id, true
                        -- Only one squad member handles the fallen enemy.
                        if finishing then order.executor = member.id end
                    elseif failed then
                        member.rejected, rejected = note, note
                    else
                        waiting = note
                    end
                end
            end
        elseif not actor.CanDoAction then
            waiting = "有弟子暂时无法行动"
        end
    end
    return working, waiting, rejected
end

local function migrateOrder(order, map)
    if order.upgrade and order.current then
        stopAttack(order, map, order.current)
        order.upgrade = nil
    end
end

local function tick(order, map, seconds)
    if order.map and order.map ~= map then return "已离开战斗地图，后续安排已停止。" end
    order.map = map
    migrateOrder(order, map)
    local available = activeMembers(order, map)
    if not next(available) then
        return "没有可继续执行的队员，后续安排已停止。"
    end
    local target, reason = currentTarget(order, map)
    if not target then return reason end
    if order.resuming then
        order.resuming = nil
        for _, member in ipairs(order.members) do
            member.sent = inFight(available[member.id], order.current, order.lethal and not target.CanDoAction) or nil
        end
    end
    local working, waiting, rejected = fight(order, available, target, order.targets[1])
    if working then
        order.interrupted, order.waitTime = 0, 0
    elseif waiting then
        order.waitTime = (order.waitTime or 0) + seconds
        if order.waitTime >= 2 and not order.waitNotice then
            order.waitNotice = true
            waitingMessage((order.lethal and "批量击杀" or "批量击倒") .. "正在等待，" .. waiting .. "。")
        end
    elseif rejected then
        return rejected .. "，后续安排已停止。"
    elseif order.current then
        order.interrupted = (order.interrupted or 0) + seconds
        if order.interrupted >= 2 then return "当前战斗已中断，后续安排已停止。" end
    end
end

function mod:Queue(actors, targets, lethal)
    local map = currentMap()
    if not map then return false, "当前地图无法安排批量击杀。" end
    local members, seenActors = {}, {}
    for _, selected in ipairs(actors) do
        local actor = find(selected)
        if not fighter(actor, map) then return false, "有弟子已离开或无法参战，请重新勾选。" end
        if groupFor(selected) then return false, actor:GetName() .. "已有批量击杀安排。" end
        if not seenActors[selected] then
            seenActors[selected] = true
            members[#members + 1] = {id = selected}
        end
    end
    if #members == 0 then return false, "请至少选择一名本门弟子。" end
    local ids, seen = {}, {}
    for _, targetId in ipairs(targets) do
        local target = wholeTarget(find(targetId), map)
        if combatTarget(target, map) then
            local id = number(target.ID)
            if id and not seen[id] then
                ids[#ids + 1] = id
                seen[id] = true
            end
        end
    end
    if #ids == 0 then return false, "请至少选择一个当前地图可攻击的目标。" end
    local order = {members = members, targets = ids, map = map, lethal = lethal == true}
    local ok, note = pcall(tick, order, map, 0)
    if not ok then
        print("[ACSMobileBatchCombat] " .. tostring(note))
        note = "无法提交原生战斗，批量击杀未开始。"
    end
    if note then
        for _, member in ipairs(order.members) do pcall(restorePolicy, member) end
        return false, note
    end
    orders[#orders + 1] = order
    return true, "已安排 " .. #members .. " 名弟子依次" .. (order.lethal and "击杀 " or "击倒 ") .. #ids .. " 个目标。"
end

function mod:OnStep(dt)
    if not next(orders) then return end
    elapsed = elapsed + (number(dt) or 0)
    if elapsed < 0.25 then return end
    local seconds = elapsed
    elapsed = 0
    local map = currentMap()
    if not map then return end
    local remaining = {}
    for _, order in ipairs(orders) do
        local ok, note = pcall(tick, order, map, seconds)
        if not ok then
            print("[ACSMobileBatchCombat] " .. tostring(note))
            note = "游戏暂时无法继续本轮批量击杀，后续安排已停止。"
        end
        if note then
            for _, member in ipairs(order.members) do pcall(restorePolicy, member) end
            message(note)
        else
            remaining[#remaining + 1] = order
        end
    end
    orders = remaining
end

local function positionOf(ids, id)
    for i, candidate in ipairs(ids) do
        if candidate == id then return i end
    end
end

local function toggle(ids, id)
    local i = positionOf(ids, id)
    if i then table.remove(ids, i) else ids[#ids + 1] = id end
end

local function menuRows(map, predicate, picked, forActors)
    local rows = {}
    local agents = listNpcs(map, predicate)
    local ordinal = {}
    for i, id in ipairs(picked) do ordinal[id] = i end
    for _, n in ipairs(agents) do
        local id = number(n.ID)
        local i = ordinal[id]
        local name = n:GetName()
        local prefix = i and (forActors and "✓  " or tostring(i) .. ". ") or ""
        local unavailable = forActors and groupFor(id) ~= nil
        local kind
        if not forActors then
            kind = n.IsLingShou and "灵宠" or n.IsBoss and "神兽" or nil
        end
        rows[#rows + 1] = {id = id, label = prefix .. name .. (kind and " · " .. kind or "") .. (unavailable and " · 执行中" or ""),
            search = name .. " " .. id .. (kind and (" " .. kind .. (kind=="灵宠" and " 宠物" or "")) or ""),
            unavailable = unavailable, pickOrder = i, selected = i ~= nil}
    end
    return rows
end

local function extend(ids, rows)
    local included = {}
    for _, id in ipairs(ids) do included[id] = true end
    for _, row in ipairs(rows) do
        if not row.unavailable and not included[row.id] then ids[#ids + 1] = row.id end
    end
end

local function editOrder(map, actors, targets)
    local scroll = GameMain:GetMod("ACSMobileScrollMenu")
    local beasts = #targets > 0
    for _, id in ipairs(targets) do
        if not beastTarget(find(id), map) then beasts = false; break end
    end
    local view = {beasts = beasts, positions = {}}
    session = view
    local function active() return session == view and currentMap() == map end
    local function close()
        if session == view then session = nil; scroll:Close(mod) end
    end
    local function show()
        if not active() then return end
        local query, offset = scroll:Position(mod)
        if view.shown ~= nil then
            local q, y = scroll:Position(mod, true)
            view.positions[view.shown] = {query = q, offset = y}
        end
        local position = view.positions[view.beasts] or {}
        view.shown = view.beasts
        local selectedMode = view.beasts
        local targetFilter = selectedMode and beastTarget or enemy
        local targetRows = menuRows(map, targetFilter, targets, false)
        local actorRows = menuRows(map, fighter, actors, true)
        local queueLabel = selectedMode and "目标" or "敌人"
        for _, id in ipairs(targets) do
            if not enemy(find(id), map) then queueLabel = "目标"; break end
        end
        local shown = {}
        view.page = shown
        local function live() return active() and view.page == shown end
        local function submit(lethal)
            if not live() then return end
            local queued, result = mod:Queue(actors, targets, lethal)
            if queued then close() else message(result) end
        end
        local ok, why = scroll:Show(mod, {
            title = title, rows = actorRows, searchPrompt = "搜索弟子", searchable = true,
            large = true, wide = true, query = query, offset = offset, active = active, close = close,
            notice = "弟子 " .. #actors .. " 名 · " .. queueLabel .. " " .. #targets .. " 个 · 按右侧编号依次作战",
            choose = function(row)
                if live() and fighter(find(row.id), map) and not groupFor(row.id) then
                    toggle(actors, row.id)
                    show()
                end
            end,
            picker = {
                title = selectedMode and "神兽／灵宠" or "敌人", rows = targetRows,
                searchPrompt = selectedMode and "搜索神兽或灵宠" or "搜索敌人", fraction = 0.47,
                query = position.query or "", offset = position.offset or 0,
                empty = selectedMode and "当前地图没有可攻击的神兽或灵宠" or nil,
                action = {label = selectedMode and "敌人" or "神兽／灵宠", run = function()
                    if live() then view.beasts = not selectedMode; show() end
                end},
                choose = function(row)
                    if live() and targetFilter(find(row.id), map) then
                        toggle(targets, row.id)
                        show()
                    end
                end
            },
            actions = {
                {label = "全选弟子", run = function() if live() then extend(actors, actorRows); show() end end},
                {label = selectedMode and "全选神兽灵宠" or "全选敌人", run = function()
                    if live() then extend(targets, targetRows); show() end
                end},
                {label = "清空选择", run = function() if live() then actors, targets = {}, {}; show() end end},
                {label = "开始击倒", run = function() submit(false) end},
                {label = "直接击杀", run = function() submit(true) end}
            }
        })
        if not ok then close(); message(tostring(why)) end
    end
    show()
end

local function selectedGroup(actors, targets)
    if #targets > 0 or #actors == 0 then return end
    local order = groupFor(actors[1])
    if not order then return end
    for i = 2, #actors do
        if groupFor(actors[i]) ~= order then return end
    end
    return order
end

function mod:Open()
    local map, actors, targets = selectable()
    if not map then return end
    local order = selectedGroup(actors, targets)
    if order then
        for i, active in ipairs(orders) do
            if active == order then table.remove(orders, i); break end
        end
        for _, member in ipairs(order.members) do restorePolicy(member) end
        message("已取消这支队伍的后续击杀。当前战斗由游戏继续处理。")
        return
    end
    local selected = {}
    for _, id in ipairs(actors) do
        if not groupFor(id) then selected[#selected + 1] = id end
    end
    editOrder(map, selected, targets)
end

local function releaseButton()
    if button and not button.isDisposed then button:Dispose() end
    button, host = nil, nil
    shownMap, shownActors, shownTargets = nil, nil, nil
end

local function sameIds(a, b)
    if not a or not b or #a ~= #b then return false end
    for i, id in ipairs(a) do if b[i] ~= id then return false end end
    return true
end

local function stillSelected()
    local map, actors, targets = selectable()
    return map ~= nil and map == shownMap and sameIds(actors, shownActors) and sameIds(targets, shownTargets)
end

local function refreshButton()
    local hud = CS.Wnd_GameMain.Instance
    local ui = hud and hud.UIInfo
    if ui ~= host then releaseButton(); host = ui end
    local map, actors, targets = selectable()
    shownMap, shownActors, shownTargets = map, actors, targets
    if not map or not ui or ui.isDisposed then
        if button and not button.isDisposed then button.visible = false end
        return
    end
    if not button or button.isDisposed then
        local b = UIPackage.CreateObject("InGame", "WndBnt3_Freesize").asButton
        b.name = "ACSBatchCombatAction"
        b.onClick:Add(function(context)
            if context then context:StopPropagation() end
            if started and b == button and b.visible and not b.isDisposed and stillSelected() then mod:Open() end
        end)
        ui:AddChild(b)
        button = b
    end
    local caption = selectedGroup(actors, targets) and "取消批量击杀" or title
    if button.title ~= caption then button.title = caption end
    button.visible = true
    GameMain.ACSRightButton(ui, button, 47)
end

function mod:OnRender()
    if not started then return end
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if nextCheck and now >= nextCheck - 0.18 and now < nextCheck then return end
    nextCheck = now + 0.18
    local ok, why = pcall(refreshButton)
    if not ok then
        if button and not button.isDisposed then button.visible = false end
        if self.lastError ~= tostring(why) then
            self.lastError = tostring(why)
            print("[ACSMobileBatchCombat] " .. self.lastError)
        end
    end
end

function mod:OnSave()
    local rows = {}
    for _, order in ipairs(orders) do
        local members = {}
        for _, member in ipairs(order.members) do
            members[#members + 1] = {id = member.id, policy = member.policy, sent = member.sent}
        end
        rows[#rows + 1] = {targets = order.targets, members = members, current = order.current,
            executor = order.executor, lethal = order.lethal, knockedOut = order.knockedOut}
    end
    return rows
end

function mod:OnLoad(rows)
    orders, elapsed, session = {}, 0, nil
    local scroll = GameMain:GetMod("ACSMobileScrollMenu", true)
    if scroll then scroll:Close(self) end
    local claimed = {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        if type(row) == "table" and type(row.targets) == "table" and #row.targets > 0 then
            local roster = row.members
            if not roster and type(row.id) == "number" then
                roster = {{id = row.id, policy = row.policy, sent = row.current ~= nil}}
            end
            local members = {}
            for _, member in ipairs(type(roster) == "table" and roster or {}) do
                if type(member) == "table" and type(member.id) == "number" and not claimed[member.id] then
                    claimed[member.id] = true
                    members[#members + 1] = member
                end
            end
            if #members > 0 then
                orders[#orders + 1] = {targets = row.targets, members = members, current = row.current,
                    executor = row.lethal == true and row.executor or nil, lethal = row.lethal == true,
                    knockedOut = row.knockedOut, resuming = row.current ~= nil, upgrade = row.lethal == nil}
            end
        end
    end
end

local function onHealthChanged(_, target, args)
    if not args or number(args[0]) ~= -1 then return end
    local map = currentMap()
    if not map or not incapacitated(target, map) then return end
    local id = number(target.ID)
    for _, order in ipairs(orders) do
        if not order.lethal and order.current == id and order.map == map then
            -- The native attack mode already excludes a fallen opponent.
            -- Record the result here; leave job cleanup and retargeting to OnStep.
            order.knockedOut = id
        end
    end
end

function mod:OnAfterLoad()
    local map = currentMap()
    if not map then return end
    for _, order in ipairs(orders) do migrateOrder(order, map) end
end

function mod:OnEnter()
    started, nextCheck = true, nil
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.NpcHealthStateChanged, onHealthChanged, self)
end

function mod:OnLeave()
    started = false
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.NpcHealthStateChanged, self)
    releaseButton()
    for _, order in ipairs(orders) do
        for _, member in ipairs(order.members) do pcall(restorePolicy, member) end
    end
    self:OnLoad(nil)
end
