local mod = GameMain:GetMod("TouchStackMove")
local event = CS.XiaWorld.g_emEvent.SelectItem
local pending, deferred
local bulk
local session = 0

-- The mobile client can expose quantities as XiaWorld.JInt/JFloat. Its stock
-- Lib.ToNumber uses the boxed value's addition operator to return a Lua number.
local function numberValue(value, field)
    if type(value) == "number" then return value end
    local kind = type(value)
    if (kind == "userdata" or kind == "table") and Lib and Lib.ToNumber then
        local ok, converted = pcall(Lib.ToNumber, value)
        if ok and type(converted) == "number" then return converted end
    end
    error("无法读取数值 "..field)
end

function mod:NumberValue(value, field) return numberValue(value, field) end

local function numberField(object, field) return numberValue(object[field], field) end

local function notify(text)
    world:ShowMsgBox(text, "地面物品")
end

local function failure(stage, err)
    local detail = tostring(err):match("^[^\r\n]*")
    return stage.."失败。\n"..detail
end

local function validKey(map, key)
    if GridMgr and type(GridMgr.KeyVaild) == "function" then return GridMgr:KeyVaild(key) end
    return map:KeyVaild(key)
end

local function itemAt(map, key)
    local things = map.Things
    if type(things.GetThingAtGrid) == "function" then
        return things:GetThingAtGrid(key, CS.XiaWorld.g_emThingType.Item)
    end
    return things:GetItemAtGrid(key)
end

local function groundItem(item, map)
    if not item or not item.IsValid or not item.AtG or item.map ~= map or not validKey(map, numberField(item, "Key")) then return nil end
    local ground = itemAt(map, numberField(item, "Key"))
    if ground and numberField(ground, "ID") == numberField(item, "ID") then return ground end
end

local function onGround(item, map)
    return groundItem(item, map) ~= nil
end

local function available(item, map)
    if not onGround(item, map) or map:IsInDark(numberField(item, "Key"), true) then return false end
    local bag = numberField(item, "InWhoseBag")
    local hand = numberField(item, "InWhoseHand")
    local free = item.FreeCount
    if free == nil and item.Lock then free = item.Lock.FreeCount end
    free = numberValue(free, "FreeCount")
    local count = numberField(item, "Count")
    local lock = item.CMDLock
    assert(lock and type(lock.IsLocked) == "boolean", "无法读取物品指令锁 CMDLock")
    assert(type(item.LockSelf) == "boolean" and type(item.IsInRemote) == "boolean", "无法读取物品锁定或收纳状态 LockSelf/IsInRemote")
    return bag <= 0 and hand <= 0 and not item.IsInRemote and not item.LockSelf
        and count > 0 and free == count and not lock.IsLocked
end

local function stackable(item)
    return item.CanStack and numberField(item.def, "MaxStack") > 1 and not item.IsArt
        and not item.IsFaBao and not item.IsRent and numberField(item, "Bind2Npc") <= 0
        and numberField(item, "TaskFlag") == 0 and not item.IsEsoterica and not item.IsFish
end

local function perishable(item)
    local rot = item.def.Item.Rot
    return rot and numberField(rot, "RotSpeed") ~= 0
end

local function compatible(item, target)
    return numberField(item, "ID") ~= numberField(target, "ID") and stackable(item) and item.def.Name == target.def.Name
        and item.StuffDef == target.StuffDef and numberField(item, "Rate") == numberField(target, "Rate")
        and item.ElementKind == target.ElementKind and numberValue(item:GetQuality(), "GetQuality") == numberValue(target:GetQuality(), "GetQuality")
        and item.m_szName == target.m_szName and numberField(item, "Hp") == numberField(target, "Hp") and numberField(item, "MaxHp") == numberField(target, "MaxHp")
end

local function canDivide(item)
    -- Native Split initializes a new piece at full health.
    return numberField(item, "Hp") == numberField(item, "MaxHp")
end

local function copyExpiry(item, remaining)
    -- RotStartDay is the remaining simulation time. Some bridges expose its
    -- property setter only through xLua's built-in member accessor.
    if xlua and type(xlua.access) == "function" then
        xlua.access(item, "RotStartDay", remaining)
    else
        item.RotStartDay = remaining
    end
    assert(numberField(item, "RotStartDay") == numberValue(remaining, "RotStartDay"), "无法保留原有保鲜时间")
end

local function restore(piece, map, origin)
    if not piece or not piece.IsValid or piece.AtG then return end
    if not itemAt(map, origin) then
        piece:SetPostion(origin, false, true, true, true)
    else
        -- The unsplit remainder occupies the origin. Put the fragment on nearby free ground.
        map:DropItem(piece, origin, false, false, true, false, 0, true, false, nil)
    end
end

local function transfer(map, source, count, key, target)
    -- Resolve every entry point before changing the source. DropItem performs the game's
    -- stack transfer, including its spiritual energy and the removal of an emptied source.
    local origin = numberField(source, "Key")
    local before = target and numberField(target, "Count")
    local whole = count == numberField(source, "Count")
    assert(type(source.SetPostion) == "function", "缺少放置接口 SetPostion")
    if not whole or target then assert(type(map.DropItem) == "function", "缺少落地接口 DropItem") end
    if whole then
        assert(type(source.PickUp) == "function", "缺少拾起接口 PickUp")
    else
        assert(type(source.Split) == "function", "缺少拆分接口 Split")
    end
    local quality = not whole and numberValue(source:GetQuality(), "GetQuality")
    if quality and quality >= 0 then assert(type(source.SetQuality) == "function", "缺少品质接口 SetQuality") end
    local expiry
    local sourceCount = numberField(source, "Count")
    if not whole and perishable(source) then
        -- Pass the source's native value back. A mobile build may box this float.
        expiry = source.RotStartDay
        numberValue(expiry, "RotStartDay")
        -- Verify the setter on the same item type before Split changes its count.
        local writable = pcall(copyExpiry, source, expiry)
        if not writable then return false, "此版本无法保留肉干或其他食物的保鲜时间，原堆未拆分。" end
    end
    local piece = whole and source or nil
    local ok, err = pcall(function()
        if whole then
            source:PickUp()
        else
            piece = source:Split(count, false)
            assert(piece and piece ~= source and numberField(piece, "Count") == count)
            if quality >= 0 then piece:SetQuality(quality) end
            if expiry ~= nil then
                copyExpiry(piece, expiry)
                assert(piece.StuffDef == source.StuffDef and numberField(piece, "Hp") == numberField(source, "Hp")
                    and numberField(piece, "Rate") == numberField(source, "Rate")
                    and numberValue(piece:GetQuality(), "GetQuality") == quality, "拆出的食物状态与原堆不同")
            end
        end
        if target then
            local received = map:DropItem(piece, key, false, false, false, false, 0, false, true, nil)
            assert(received == target and numberField(target, "Count") == before + count)
        else
            piece:SetPostion(key, false, true, true, true)
            assert(onGround(piece, map) and numberField(piece, "Key") == key)
        end
    end)
    if ok then return true end
    -- A native callback can report an error after it has already consumed a piece.
    -- Never replay a transfer or restore an item whose units are now in the target.
    if target and numberField(target, "Count") == before + count then
        local manager = CS.XiaWorld.ThingMgr.Instance
        if piece and piece.IsValid and manager:FindThingByID(numberField(piece, "ID")) == piece then
            if piece.AtG or numberField(piece, "Count") ~= count then return false, "目标已收到物品，但来源状态不明，请核对两堆数量" end
            -- DropItem has already credited this many units. Finish only its pending disposal.
            manager:RemoveThing(piece, false, false)
        end
        return true
    end
    if target and numberField(target, "Count") ~= before then
        return false, "目标数量发生部分变化，请核对两堆数量"
    end
    if expiry ~= nil and not target and piece and piece ~= source and piece.IsValid and not piece.AtG
        and numberField(piece, "Count") == count and numberField(source, "Count") == sourceCount - count
        and groundItem(source, map) and numberField(source, "Key") == origin then
        -- Put the fragment back into its original stack (including its ling).
        -- Native combine keeps that stack's original expiration and condition.
        pcall(map.DropItem, map, piece, origin, false, false, false, false, 0, false, true, nil)
        if numberField(source, "Count") == sourceCount then
            local manager = CS.XiaWorld.ThingMgr.Instance
            if piece.IsValid and not piece.AtG and manager:FindThingByID(numberField(piece, "ID")) == piece then
                manager:RemoveThing(piece, false, false)
            end
            return false, err
        end
        if numberField(source, "Count") ~= sourceCount - count then return false, "原堆数量有变化，请核对拆分结果。" end
    end
    restore(piece, map, origin)
    return false, err
end

local function matchingIds(map, name)
    local snapshot = {}
    local manager = CS.XiaWorld.ThingMgr.Instance
    if type(manager.GetThingList) ~= "function" then
        local ids = map.Things:GetNameItemList(name)
        if ids then for i = 0, numberField(ids, "Count") - 1 do snapshot[#snapshot + 1] = numberValue(ids[i], "ID") end end
    else
        local items = manager:GetThingList(CS.XiaWorld.g_emThingType.Item, name)
        if not items then return snapshot end
        for i = 0, numberField(items, "Count") - 1 do
            local item = items[i]
            if item and item.IsValid and item.map == map and item.def.Name == name then
                snapshot[#snapshot + 1] = numberField(item, "ID")
            end
        end
    end
    return snapshot
end

local function merge(target, map, selectedIds, first, job)
    local snapshot = selectedIds or matchingIds(map, target.def.Name)
    local moved, stacks = 0, 0
    local food = perishable(target)
    local earlier, tooFarApart, oversized, usesEarlierExpiry = false, false, false, false
    for index = first or 1, #snapshot do
        if job then job.step() end
        local id = snapshot[index]
        if not available(target, map) then break end
        local room = numberField(target.def, "MaxStack") - numberField(target, "Count")
        if room <= 0 then break end
        local item = groundItem(CS.XiaWorld.ThingMgr.Instance:FindThingByID(id), map)
        if available(item, map) and compatible(item, target)
            and not map.Things:GetThingAtGrid(numberField(item, "Key"), CS.XiaWorld.g_emThingType.Building) then
            local count = math.min(room, numberField(item, "Count"))
            -- RotStartDay is remaining simulation time. Native stacking keeps the target's
            -- clock. Absorbing a fresher whole stack into an older one cannot renew its shelf life.
            local sourceClock = food and numberField(item, "RotStartDay")
            local targetClock = food and numberField(target, "RotStartDay")
            if food and (math.abs(sourceClock - targetClock) >= 600
                or (sourceClock <= 0) ~= (targetClock <= 0)) then
                -- Game definitions initialize DaysToRotStart * 600 simulation seconds.
                tooFarApart = true
            elseif food and sourceClock < targetClock then
                earlier = true
            elseif food and count < numberField(item, "Count") then
                oversized = true
            elseif (count == numberField(item, "Count") or canDivide(item)) and map:GirdCanDrop(numberField(target, "Key"), count, item.def, false, nil) then
                local shortens = food and sourceClock > targetClock
                local done, err = transfer(map, item, count, numberField(target, "Key"), target)
                if not done then
                    if job then error(failure("转移下一堆", err), 0) end
                    return "已合并 "..moved.." 个。"..failure("转移下一堆", err)
                end
                if job then job.moved = job.moved + count end
                moved, stacks = moved + count, stacks + 1
                usesEarlierExpiry = usesEarlierExpiry or shortens
            end
        end
    end
    if moved == 0 and numberField(target, "Count") < numberField(target.def, "MaxStack") then
        if earlier then return "有更早到期的同类物品。请点剩余保鲜时间最短的一堆，再选「合并同类」。" end
        if tooFarApart then return "两堆的新鲜程度相差较大。只合并腐朽状态相同、剩余保鲜时间相差不足一个游戏日的物品。" end
        if oversized then return "该堆剩余容量放不下另一整堆。易腐物品仅支持整堆合入。" end
        return "没有可合并的物品。需要另一堆同种、同主料、同品质、同耐久且空闲的地面物品。"
    end
    local result = "从 "..stacks.." 堆合入 "..moved.." 个，当前 "..numberField(target, "Count").." / "..numberField(target.def, "MaxStack").."。"
    if usesEarlierExpiry then result = result.."\n保鲜时间沿用目标堆，差值不足一个游戏日。" end
    return result
end

function mod:SnapshotSelected(map, selection)
    local ids, seen = {}, {}
    for index = 0, numberField(selection, "Count") - 1 do
        local item = selection[index]
        if item and item.IsValid and item.map == map and item.ThingType == CS.XiaWorld.g_emThingType.Item then
            local id = numberField(item, "ID")
            if not seen[id] then
                ids[#ids + 1], seen[id] = id, true
            end
        end
    end
    return ids
end

local function mergeSelection(job, ids)
    local map, manager = job.map, CS.XiaWorld.ThingMgr.Instance
    local groups = {}
    for _, id in ipairs(ids) do
        job.step()
        local item = groundItem(manager:FindThingByID(id), map)
        if available(item, map) and stackable(item)
            and not map.Things:GetThingAtGrid(numberField(item, "Key"), CS.XiaWorld.g_emThingType.Building) then
            local count = numberField(item, "Count")
            if count < numberField(item.def, "MaxStack") then
                local stuff = item.StuffDef
                local key = item.def.Name.."\0"..(stuff and stuff.Name or "")
                local group = groups[key] or {}
                groups[key] = group
                group[#group + 1] = {id = id, count = count,
                    expiry = perishable(item) and numberField(item, "RotStartDay") or 0}
            end
        end
    end
    for _, group in pairs(groups) do
        -- Prefer earlier expiry, then the fullest stack. Never reconsider a finished target as a donor.
        table.sort(group, function(a, b)
            if a.expiry ~= b.expiry then return a.expiry < b.expiry end
            if a.count ~= b.count then return a.count > b.count end
            return a.id < b.id
        end)
        local groupIds = {}
        for i, row in ipairs(group) do groupIds[i] = row.id end
        for i = 1, #groupIds - 1 do
            job.step()
            local target = groundItem(manager:FindThingByID(groupIds[i]), map)
            if available(target, map) and stackable(target)
                and numberField(target, "Count") < numberField(target.def, "MaxStack")
                and not map.Things:GetThingAtGrid(numberField(target, "Key"), CS.XiaWorld.g_emThingType.Building)
                and map:GirdCanDrop(numberField(target, "Key"), 1, target.def, false, nil) then
                merge(target, map, groupIds, i + 1, job)
            end
        end
    end
end

function mod:MergeSelected(ids, map)
    if bulk then notify("正在合并上次选中的物品。"); return end
    if map ~= CS.XiaWorld.World.Instance.map or not ids or #ids < 2 then
        notify("请在当前地图选择至少两堆地面物品。"); return
    end
    pending, deferred = nil, nil
    local job, budget = {map = map, moved = 0}, 0
    -- Yield only between complete operations so large selections can span frames.
    job.step = function()
        budget = budget + 1
        if budget > 40 then budget = 1; coroutine.yield() end
    end
    job.thread = coroutine.create(function() mergeSelection(job, ids) end)
    bulk = job
end

local function destination(action, map, key)
    if pending ~= action or action.map ~= map then return false, "该次操作已经结束。" end
    if not available(action.item, map) or numberField(action.item, "Key") ~= action.origin then
        return false, "原物品已被搬走或占用。"
    end
    if action.split and (numberField(action.item, "Count") < 2 or not canDivide(action.item)) then return false, "当前这堆无法拆分。" end
    if not validKey(map, key) or map:IsInDark(key, true) or itemAt(map, key)
        or not map:GirdCanDrop(key, action.split and 1 or numberField(action.item, "Count"), action.item.def, false, nil) then
        return false, "请点击另一处可放置物品的空地。"
    end
    return true
end

local function apply(action, map, key)
    local ok, valid, why = pcall(destination, action, map, key)
    if not ok or not valid then
        if pending == action then notify(ok and why or failure("检查目标格", valid)) end
        return
    end
    pending = nil
    local called, done, err = pcall(transfer, map, action.item, action.split and 1 or numberField(action.item, "Count"), key)
    if not called or not done then notify(failure("放置物品", called and err or done)) end
end

function mod:Run(kind, item, buttonSession)
    if bulk then notify("正在合并上次选中的物品。"); return end
    if buttonSession ~= nil and buttonSession ~= session then notify("物品按钮已过期，请重新点选。"); return end
    local stage = "读取选中物品"
    local ok, message = pcall(function()
        local map = CS.XiaWorld.World.Instance.map
        if kind == "merge" and buttonSession ~= nil then
            local picker = CS.XiaWorld.UILogicMode_Select
            local selection = picker and picker.Instance and picker.Instance.SelectThings
            if selection and numberField(selection, "Count") > 1 then
                self:MergeSelected(self:SnapshotSelected(map, selection), map)
                return
            end
        end
        if type(item) == "number" then
            item = CS.XiaWorld.ThingMgr.Instance:FindThingByID(item)
        elseif item == nil then
            item = world:GetSelectThing()
        end
        item = groundItem(item, map)
        stage = "检查物品占用"
        if not available(item, map) then return "请先选择一件放在地图上且未被占用的物品。" end
        if kind == "merge" then
            stage = "检查堆叠属性"
            if not stackable(item) then return "该物品不能堆叠。" end
            if numberField(item, "Count") >= numberField(item.def, "MaxStack") then return "选中的目标堆已经满了。" end
            stage = "查找和合并同类物品"
            return merge(item, map)
        end
        local split = kind == "split"
        if not split and kind ~= "move" then return "未识别的物品操作。" end
        if split and (not stackable(item) or numberField(item, "Count") < 2 or not canDivide(item)) then
            return "拆分需要同一堆里至少有两个可堆叠、耐久完好的物品。"
        end
        stage = "打开目标选格"
        local action = {item = item, map = map, origin = numberField(item, "Key"), split = split}
        pending = action
        world:EnterUILuaMode("TableCtrl", {
            KC = "Walkable|InLight", HeadMsg = split and "点击空地放下一个物品" or "点击空地移动整堆",
            Self = action, Check = function(...)
                local checked, result, why = pcall(destination, ...)
                if not checked then return false, failure("检查目标格", result) end
                return result, why
            end, Apply = apply
        })
    end)
    if not ok then
        pending = nil
        notify(failure(stage, message))
    elseif message then notify(message) end
end

function mod:SelectedAction(kind) self:Run(kind) end
function mod:Choose(item, split) self:Run(split and "split" or "move", item) end

local buttons = {
    {"移动物品", "move", "点可放置的空格，整堆移到那里。"},
    {"拆分一个", "split", "点空格，从这堆分出一个。"},
    {"合并同类", "merge", "把地图上符合堆叠条件的同类物品合入本堆，直到堆满。"}
}

local function pickSource(kind, map)
    local request = {map = map, kind = kind}
    pending = request
    local function sourceAt(r, m, key)
        if pending ~= r or m ~= r.map or not validKey(m, key) then return nil end
        local item = itemAt(m, key)
        if available(item, m) then return item end
    end
    world:EnterUILuaMode("TableCtrl", {
        KC = "Item|InLight", HeadMsg = kind == "merge" and "点击要合入的目标物品堆" or "点击要移动或拆分的地面物品",
        Self = request,
        Check = function(r, m, key)
            local ok, item = pcall(sourceAt, r, m, key)
            if not ok then return false, failure("读取地面物品", item) end
            if item then return true end
            return false, "请选择一堆空闲的地面物品。"
        end,
        Apply = function(r, m, key)
            if pending ~= r or m ~= r.map then return end
            local ok, item = pcall(sourceAt, r, m, key)
            if not ok then notify(failure("读取地面物品", item)); return end
            if not item then notify("选中的物品已被搬走或占用。"); return end
            pending = nil
            -- The stock picker leaves its mode after Apply returns. Start the next
            -- picker on the next render so its target is still active on touch.
            deferred = {kind = r.kind, map = m, item = item}
        end
    })
end

local function menuAction(kind)
    local map = CS.XiaWorld.World.Instance.map
    local multi
    local ok, item = pcall(function()
        local selectMode = CS.XiaWorld.UILogicMode_Select
        local selected = selectMode and selectMode.Instance and selectMode.Instance.SelectThings
        if selected and numberField(selected, "Count") ~= 1 then
            if kind == "merge" and numberField(selected, "Count") > 1 then
                multi = mod:SnapshotSelected(map, selected)
            end
            return nil
        end
        return groundItem(selected and selected[0] or world:GetSelectThing(), map)
    end)
    local windows = GameMain:GetMod("Windows", true)
    local popup = windows and windows:GetWindow("ModListWindow")
    if popup then popup:Hide() end
    if not ok then notify(failure("读取已选物品", item)); return end
    if multi then mod:MergeSelected(multi, map); return end
    deferred = {kind = kind, map = map, item = ok and item or nil}
end

local function registerMenu()
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if not menu or not menu.register then return end
    for _, button in ipairs(buttons) do
        local kind = button[2]
        menu:register("移动合并拆分", button[1], function() menuAction(kind) end)
    end
end

function mod:OnInit() registerMenu() end
function mod:OnRender()
    if bulk then
        local job = bulk
        if job.map ~= CS.XiaWorld.World.Instance.map then bulk = nil; return end
        local ok, err = coroutine.resume(job.thread)
        if not ok or coroutine.status(job.thread) == "dead" then
            bulk = nil
            if not ok then
                notify("已确认合入 "..job.moved.." 个。"..failure("处理所选物品", err))
            elseif job.moved > 0 then
                notify("已在所选范围内合入 "..job.moved.." 个物品。")
            else
                notify("所选范围内没有能合并的空闲物品。请检查原料、品质、剩余容量及食物保鲜时间。")
            end
        end
        return
    end
    local request = deferred
    if not request then return end
    deferred = nil
    if request.map ~= CS.XiaWorld.World.Instance.map then return end
    if request.item then self:Run(request.kind, request.item); return end
    local ok, err = pcall(pickSource, request.kind, request.map)
    if not ok then pending = nil; notify(failure("打开物品选格", err)) end
end

local function decorate(_, item)
    if not item or not item.IsValid then return end
    for _, b in ipairs(buttons) do
        item:RemoveBtnData(b[1])
        local cmd = string.format("GameMain:GetMod('TouchStackMove'):Run('%s',%d,%d)", b[2], numberField(item, "ID"), session)
        item:AddBtnData(b[1], "res/Sprs/ui/icon_hand", cmd, b[3], nil)
    end
end

function mod:OnEnter()
    registerMenu()
    GameMain:GetMod("_Event"):RegisterEvent(event, decorate, self)
end
function mod:OnLeave()
    bulk = nil
    session = session + 1
    pending, deferred = nil, nil
    GameMain:GetMod("_Event"):UnRegisterEvent(event, self)
end
