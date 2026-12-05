local mod = GameMain:GetMod("ACSMobileBatchCombat")
local title = "批量击杀"
local orders, elapsed = {}, 0
local button, host, started, nextCheck
local shownMap, shownActor, shownTargets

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
        and n.FightBody and n.JobEngine
end

local function enemy(n, map)
    -- Use the game's hostile camp classification. Neutral animals, visitors,
    -- corpses and carried units belong to other native workflows.
    return localNpc(n, map) and n.IsEnemyThing and not n.IsCorpse and not n.Hide and not n.InDark
end

local function find(id)
    return CS.XiaWorld.ThingMgr.Instance:FindThingByID(id)
end

local function selectable()
    local map = currentMap()
    if not map then return end
    local e = CS.XiaWorld
    local mode = e.UILogicMode_Select.Instance
    if not mode or e.UILogicMgr.Instance:GetCurMode() ~= mode then return end
    local list = mode.SelectThings
    local count = list and number(list.Count) or 0
    if count == 0 then
        local current = mode.CurSelectThing
        if fighter(current, map) then return map, current end
        if enemy(current, map) then return map, nil, {current} end
    end
    if count == 1 and fighter(list[0], map) then return map, list[0] end
    local targets = {}
    for i = 0, count - 1 do
        if enemy(list[i], map) then targets[#targets + 1] = list[i] end
    end
    if #targets > 0 then return map, nil, targets end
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

local function restorePolicy(order, body)
    if not body or not order.policy then return end
    if type(order.policy.auto) == "boolean" and body.AutoNext == false then body.AutoNext = order.policy.auto end
    if type(order.policy.must) == "boolean" and body.MustAutoNext == false then body.MustAutoNext = order.policy.must end
    order.policy = nil
end

local function endOrder(id, text)
    local order = orders[id]
    if not order then return end
    orders[id] = nil
    local actor = find(id)
    if actor and actor.IsValid and (not order.map or actor.map == order.map) then
        restorePolicy(order, actor.FightBody)
    end
    if text then message(text) end
end

local function ready(actor)
    return actor.CanDoAction and actor.JobEngine:CanInterruptJob()
end

local function begin(actor, target, order)
    local body = actor.FightBody
    if not order.policy then
        order.policy = {auto = body.AutoNext, must = body.MustAutoNext}
    end
    -- Disable native automatic chaining only while our queue owns this
    -- fighter. The player may still use normal disengage or retarget controls.
    body.AutoNext, body.MustAutoNext = false, false
    body.RunAway = 0
    actor:FightWithOnly(target, true, false)
    order.current = number(target.ID)
    order.execution = not target.CanDoAction
    order.interrupted = 0
end

local function targetChanged(body, id)
    local target = body.Target
    return body.IsFighting and target and target.IsValid and not target.IsDeath and number(target.ID) ~= id
end

local function tick(id, order, map, seconds)
    local actor = find(id)
    if not fighter(actor, map) or (order.map and order.map ~= map) then
        endOrder(id, "执行者已离开当前地图，本轮批量击杀结束。")
        return
    end
    order.map = map
    local body = actor.FightBody
    local target = order.current and find(order.current)
    if enemy(target, map) then
        if targetChanged(body, order.current) then
            endOrder(id, "当前战斗目标已更改，已取消后续批量击杀。")
            return
        end
        if not actor.CanDoAction then return end
        if target.CanDoAction then order.execution = false end
        -- Turning a fallen but living hostile into the native KillNpc task
        -- requires passing it back to FightWithOnly after it has fallen.
        if not target.CanDoAction and not order.execution and ready(actor) then
            begin(actor, target, order)
            return
        end
        if body.IsFighting and body.Target and number(body.Target.ID) == order.current then
            order.interrupted = 0
        else
            order.interrupted = (order.interrupted or 0) + seconds
            if order.interrupted >= 2 then
                endOrder(id, "当前敌人尚未击倒，原生战斗已中断，已取消后续批量击杀。")
            end
        end
        return
    end
    if order.current then
        if target and target.IsValid and target.map == map and not target.IsDeath and not target.IsCorpse then
            endOrder(id, "当前目标已无法继续攻击，已取消后续批量击杀。")
            return
        end
        table.remove(order.targets, 1)
        order.current, order.execution = nil, nil
    end
    while #order.targets > 0 do
        target = find(order.targets[1])
        if enemy(target, map) then break end
        table.remove(order.targets, 1)
    end
    if #order.targets == 0 then
        endOrder(id, "本轮批量击杀已结束。")
    elseif ready(actor) and not targetChanged(body, order.targets[1]) then
        begin(actor, target, order)
    end
end

function mod:Queue(actor, targets)
    local map = currentMap()
    if not map or not fighter(actor, map) then return false, "请选择本门可战斗的弟子。" end
    local id = number(actor.ID)
    if orders[id] then return false, "这名弟子已有批量击杀安排，请先取消后续任务。" end
    local ids, seen = {}, {}
    for _, n in ipairs(targets) do
        local targetId = enemy(n, map) and number(n.ID)
        if targetId and not seen[targetId] then
            ids[#ids + 1] = targetId
            seen[targetId] = true
        end
    end
    if #ids == 0 then return false, "请至少选择一名当前地图的敌人。" end
    orders[id] = {targets = ids, map = map}
    return true, "已安排 " .. actor:GetName() .. " 依次击杀 " .. #ids .. " 个目标。"
end

function mod:OnStep(dt)
    if not next(orders) then return end
    elapsed = elapsed + (dt or 0)
    if elapsed < 0.25 then return end
    local seconds = elapsed
    elapsed = 0
    local map = currentMap()
    if not map then return end
    for id, order in pairs(orders) do
        local ok, why = pcall(tick, id, order, map, seconds)
        if not ok then
            print("[ACSMobileBatchCombat] " .. tostring(why))
            pcall(endOrder, id, "游戏暂时无法继续本轮批量击杀，已停止安排后续目标。")
        end
    end
end

local function targetPicker(scroll, map, actor, targets, back)
    local order = {}
    for _, n in ipairs(targets or {}) do order[#order + 1] = n end
    local function show(query, offset)
        local enemies, rows, picked = listNpcs(map, enemy), {}, {}
        for i, n in ipairs(order) do picked[number(n.ID)] = i end
        for _, n in ipairs(enemies) do
            local i = picked[number(n.ID)]
            rows[#rows + 1] = {label = (i and ("✓ " .. i .. "　") or "") .. n:GetName(), id = number(n.ID), npc = n}
        end
        local ok, why = scroll:Show(mod, {
            title = title .. " · " .. actor:GetName(), rows = rows, searchable = true, query = query, offset = offset,
            notice = "已选 " .. #order .. " 个敌人 · 依勾选顺序行动",
            active = function() return currentMap() == map and fighter(actor, map) end,
            back = back,
            choose = function(row, q, y)
                local i = picked[row.id]
                if i then table.remove(order, i) else order[#order + 1] = row.npc end
                show(q, y)
            end,
            actions = {
                {label = "全选", run = function(q, y)
                    for _, n in ipairs(enemies) do
                        if not picked[number(n.ID)] then order[#order + 1] = n end
                    end
                    show(q, y)
                end},
                {label = "清空", run = function(q, y) order = {}; show(q, y) end},
                {label = "开始击杀", run = function()
                    local queued, result = mod:Queue(actor, order)
                    if queued then scroll:Close(mod) end
                    message(result)
                end}
            }
        })
        if not ok then message(tostring(why)) end
    end
    show()
end

function mod:Open()
    local map, actor, targets = selectable()
    if not map then return end
    if actor and orders[number(actor.ID)] then
        endOrder(number(actor.ID), "已取消后续批量击杀。当前战斗由游戏继续处理。")
        return
    end
    local scroll = GameMain:GetMod("ACSMobileScrollMenu")
    if actor then targetPicker(scroll, map, actor); return end
    local function chooseActor()
        local rows = {}
        for _, n in ipairs(listNpcs(map, fighter)) do
            local id = number(n.ID)
            if not orders[id] then rows[#rows + 1] = {label = n:GetName(), id = id, npc = n} end
        end
        if #rows == 0 then message("当前没有能安排的本门弟子。"); return end
        local ok, why = scroll:Show(mod, {
            title = title .. " · 选择弟子", rows = rows, searchable = true,
            active = function() return currentMap() == map end,
            choose = function(row)
                if fighter(row.npc, map) and not orders[row.id] then
                    targetPicker(scroll, map, row.npc, targets, chooseActor)
                end
            end
        })
        if not ok then message(tostring(why)) end
    end
    chooseActor()
end

local function releaseButton()
    if button and not button.isDisposed then button:Dispose() end
    button, host = nil, nil
    shownMap, shownActor, shownTargets = nil, nil, nil
end

local function stillSelected()
    local map, actor, targets = selectable()
    if map ~= shownMap or actor ~= shownActor or (targets == nil) ~= (shownTargets == nil) then return false end
    if targets then
        if #targets ~= #shownTargets then return false end
        for i, n in ipairs(targets) do if n ~= shownTargets[i] then return false end end
    end
    return map ~= nil
end

local function refreshButton()
    local hud = CS.Wnd_GameMain.Instance
    local ui = hud and hud.UIInfo
    if ui ~= host then releaseButton(); host = ui end
    local map, actor, targets = selectable()
    shownMap, shownActor, shownTargets = map, actor, targets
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
    local caption = actor and orders[number(actor.ID)] and "取消批量击杀" or title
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
    for id, order in pairs(orders) do
        rows[#rows + 1] = {id = id, targets = order.targets, current = order.current,
            execution = order.execution, policy = order.policy}
    end
    return rows
end

function mod:OnLoad(rows)
    orders, elapsed = {}, 0
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        if type(row.id) == "number" and type(row.targets) == "table" and #row.targets > 0 then
            orders[row.id] = {targets = row.targets, current = row.current,
                execution = row.execution, policy = row.policy}
        end
    end
end

function mod:OnEnter()
    started, nextCheck = true, nil
end

function mod:OnLeave()
    started = false
    releaseButton()
    local scroll = GameMain:GetMod("ACSMobileScrollMenu", true)
    if scroll then scroll:Close(self) end
    for id in pairs(orders) do pcall(endOrder, id) end
    self:OnLoad(nil)
end
