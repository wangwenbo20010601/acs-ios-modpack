local mod = GameMain:GetMod("TouchStackMove")
local event = CS.XiaWorld.g_emEvent.SelectItem
local pending, deferred
local session = 0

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
    if not item or not item.IsValid or not item.AtG or item.map ~= map or not validKey(map, item.Key) then return nil end
    local ground = itemAt(map, item.Key)
    if ground and ground.ID == item.ID then return ground end
end

local function onGround(item, map)
    return groundItem(item, map) ~= nil
end

local function available(item, map)
    if not onGround(item, map) or map:IsInDark(item.Key, true) then return false end
    local bag = assert(tonumber(item.InWhoseBag), "无法读取物品背包状态 InWhoseBag")
    local hand = assert(tonumber(item.InWhoseHand), "无法读取物品持有状态 InWhoseHand")
    local free = item.FreeCount
    if free == nil and item.Lock then free = item.Lock.FreeCount end
    assert(type(free) == "number", "无法读取物品可用数量 FreeCount")
    local lock = item.CMDLock
    assert(lock and type(lock.IsLocked) == "boolean", "无法读取物品指令锁 CMDLock")
    assert(type(item.LockSelf) == "boolean" and type(item.IsInRemote) == "boolean", "无法读取物品锁定或收纳状态 LockSelf/IsInRemote")
    return bag <= 0 and hand <= 0 and not item.IsInRemote and not item.LockSelf
        and item.Count > 0 and free == item.Count and not lock.IsLocked
end

local function stackable(item)
    return item.CanStack and item.def.MaxStack > 1 and not item.IsArt
        and not item.IsFaBao and not item.IsRent and item.Bind2Npc <= 0
        and item.TaskFlag == 0 and not item.IsEsoterica and not item.IsFish
end

local function perishable(item)
    local rot = item.def.Item.Rot
    return rot and rot.RotSpeed ~= 0
end

local function compatible(item, target)
    return item.ID ~= target.ID and stackable(item) and item.def.Name == target.def.Name
        and item.StuffDef == target.StuffDef and item.Rate == target.Rate
        and item.ElementKind == target.ElementKind and item:GetQuality() == target:GetQuality()
        and item.m_szName == target.m_szName and item.Hp == target.Hp and item.MaxHp == target.MaxHp
end

local function canDivide(item)
    -- Native Split initializes the new piece at full health and with a new spoilage clock.
    return item.Hp == item.MaxHp and not perishable(item)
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
    local origin = source.Key
    local before = target and target.Count
    local whole = count == source.Count
    assert(type(source.SetPostion) == "function", "缺少放置接口 SetPostion")
    if not whole or target then assert(type(map.DropItem) == "function", "缺少落地接口 DropItem") end
    if whole then
        assert(type(source.PickUp) == "function", "缺少拾起接口 PickUp")
    else
        assert(type(source.Split) == "function", "缺少拆分接口 Split")
    end
    local quality = not whole and source:GetQuality()
    if quality and quality >= 0 then assert(type(source.SetQuality) == "function", "缺少品质接口 SetQuality") end
    local piece = whole and source or nil
    local ok, err = pcall(function()
        if whole then
            source:PickUp()
        else
            piece = source:Split(count, false)
            assert(piece and piece ~= source and piece.Count == count)
            if quality >= 0 then piece:SetQuality(quality) end
        end
        if target then
            local received = map:DropItem(piece, key, false, false, false, false, 0, false, true, nil)
            assert(received == target and target.Count == before + count)
        else
            piece:SetPostion(key, false, true, true, true)
            assert(onGround(piece, map) and piece.Key == key)
        end
    end)
    if ok then return true end
    -- A native callback can report an error after it has already consumed a piece.
    -- Never replay a transfer or restore an item whose units are now in the target.
    if target and target.Count == before + count then
        local manager = CS.XiaWorld.ThingMgr.Instance
        if piece and piece.IsValid and manager:FindThingByID(piece.ID) == piece then
            if piece.AtG or piece.Count ~= count then return false, "目标已收到物品，但来源状态不明，请核对两堆数量" end
            -- DropItem has already credited this many units. Finish only its pending disposal.
            manager:RemoveThing(piece, false, false)
        end
        return true
    end
    if target and target.Count ~= before then
        return false, "目标数量发生部分变化，请核对两堆数量"
    end
    restore(piece, map, origin)
    return false, err
end

local function matchingIds(map, name)
    local snapshot = {}
    local manager = CS.XiaWorld.ThingMgr.Instance
    if type(manager.GetThingList) ~= "function" then
        local ids = map.Things:GetNameItemList(name)
        if ids then for i = 0, ids.Count - 1 do snapshot[#snapshot + 1] = ids[i] end end
    else
        local items = manager:GetThingList(CS.XiaWorld.g_emThingType.Item, name)
        if not items then return snapshot end
        for i = 0, items.Count - 1 do
            local item = items[i]
            if item and item.IsValid and item.map == map and item.def.Name == name then
                snapshot[#snapshot + 1] = item.ID
            end
        end
    end
    return snapshot
end

local function merge(target, map)
    local snapshot = matchingIds(map, target.def.Name)
    local moved, stacks = 0, 0
    local food = perishable(target)
    local earlier, tooFarApart, oversized, usesEarlierExpiry = false, false, false, false
    for _, id in ipairs(snapshot) do
        if not available(target, map) then break end
        local room = target.def.MaxStack - target.Count
        if room <= 0 then break end
        local item = groundItem(CS.XiaWorld.ThingMgr.Instance:FindThingByID(id), map)
        if available(item, map) and compatible(item, target)
            and not map.Things:GetThingAtGrid(item.Key, CS.XiaWorld.g_emThingType.Building) then
            local count = math.min(room, item.Count)
            -- RotStartDay is remaining simulation time. Native stacking keeps the target's
            -- clock. Absorbing a fresher whole stack into an older one cannot renew its shelf life.
            if food and (type(item.RotStartDay) ~= "number" or type(target.RotStartDay) ~= "number") then
                error("无法核对剩余保鲜时间 RotStartDay")
            elseif food and (math.abs(item.RotStartDay - target.RotStartDay) >= 600
                or (item.RotStartDay <= 0) ~= (target.RotStartDay <= 0)) then
                -- Game definitions initialize DaysToRotStart * 600 simulation seconds.
                tooFarApart = true
            elseif food and item.RotStartDay < target.RotStartDay then
                earlier = true
            elseif food and count < item.Count then
                oversized = true
            elseif (count == item.Count or canDivide(item)) and map:GirdCanDrop(target.Key, count, item.def, false, nil) then
                local shortens = food and item.RotStartDay > target.RotStartDay
                local done, err = transfer(map, item, count, target.Key, target)
                if not done then
                    return "已合并 "..moved.." 个。"..failure("转移下一堆", err)
                end
                moved, stacks = moved + count, stacks + 1
                usesEarlierExpiry = usesEarlierExpiry or shortens
            end
        end
    end
    if moved == 0 and target.Count < target.def.MaxStack then
        if earlier then return "有更早到期的同类物品。请点剩余保鲜时间最短的一堆，再选「合并同类」。" end
        if tooFarApart then return "两堆的新鲜程度相差较大。只合并腐朽状态相同、剩余保鲜时间相差不足一个游戏日的物品。" end
        if oversized then return "该堆剩余容量放不下另一整堆。易腐物品仅支持整堆合入。" end
        return "没有可合并的物品。需要另一堆同种、同主料、同品质、同耐久且空闲的地面物品。"
    end
    local result = "从 "..stacks.." 堆合入 "..moved.." 个，当前 "..target.Count.." / "..target.def.MaxStack.."。"
    if usesEarlierExpiry then result = result.."\n保鲜时间沿用目标堆，差值不足一个游戏日。" end
    return result
end

local function destination(action, map, key)
    if pending ~= action or action.map ~= map then return false, "该次操作已经结束。" end
    if not available(action.item, map) or action.item.Key ~= action.origin then
        return false, "原物品已被搬走或占用。"
    end
    if action.split and (action.item.Count < 2 or not canDivide(action.item)) then return false, "当前这堆无法拆分。" end
    if not validKey(map, key) or map:IsInDark(key, true) or itemAt(map, key)
        or not map:GirdCanDrop(key, action.split and 1 or action.item.Count, action.item.def, false, nil) then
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
    local called, done, err = pcall(transfer, map, action.item, action.split and 1 or action.item.Count, key)
    if not called or not done then notify(failure("放置物品", called and err or done)) end
end

function mod:Run(kind, item, buttonSession)
    if buttonSession ~= nil and buttonSession ~= session then notify("物品按钮已过期，请重新点选。"); return end
    local stage = "读取选中物品"
    local ok, message = pcall(function()
        local map = CS.XiaWorld.World.Instance.map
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
            if item.Count >= item.def.MaxStack then return "选中的目标堆已经满了。" end
            stage = "查找和合并同类物品"
            return merge(item, map)
        end
        local split = kind == "split"
        if not split and kind ~= "move" then return "未识别的物品操作。" end
        if split and (not stackable(item) or item.Count < 2 or not canDivide(item)) then
            return "拆分需要至少两个可堆叠的完好物品；易腐物品仅支持整堆移动。"
        end
        stage = "打开目标选格"
        local action = {item = item, map = map, origin = item.Key, split = split}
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
    local ok, item = pcall(function()
        local selectMode = CS.XiaWorld.UILogicMode_Select
        local selected = selectMode and selectMode.Instance and selectMode.Instance.SelectThings
        if selected and selected.Count ~= 1 then return nil end
        return groundItem(selected and selected[0] or world:GetSelectThing(), map)
    end)
    local windows = GameMain:GetMod("Windows", true)
    local popup = windows and windows:GetWindow("ModListWindow")
    if popup then popup:Hide() end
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
        local cmd = string.format("GameMain:GetMod('TouchStackMove'):Run('%s',%d,%d)", b[2], item.ID, session)
        item:AddBtnData(b[1], "res/Sprs/ui/icon_hand", cmd, b[3], nil)
    end
end

function mod:OnEnter()
    registerMenu()
    GameMain:GetMod("_Event"):RegisterEvent(event, decorate, self)
end
function mod:OnLeave()
    session = session + 1
    pending, deferred = nil, nil
    GameMain:GetMod("_Event"):UnRegisterEvent(event, self)
end
