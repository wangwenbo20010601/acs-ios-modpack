local mod = GameMain:GetMod("TouchStackMove")
local event = CS.XiaWorld.g_emEvent.SelectItem
local pending, deferred

local function notify(text)
    world:ShowMsgBox(text, "地面物品")
end

local function onGround(item, map)
    return item and item.IsValid and item.AtG and item.map == map
        and map:KeyVaild(item.Key) and map.Things:GetItemAtGrid(item.Key) == item
end

local function available(item, map)
    return onGround(item, map) and not map:IsInDark(item.Key, true)
        and item.InWhoseBag <= 0 and item.InWhoseHand <= 0 and not item.IsInRemote
        and not item.LockSelf and item.Count > 0 and item.FreeCount == item.Count
        and not (item.CMDLock and item.CMDLock.IsLocked)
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
    return item ~= target and stackable(item) and item.def == target.def
        and item.StuffDef == target.StuffDef and item.Rate == target.Rate
        and item.ElementKind == target.ElementKind and item:GetQuality() == target:GetQuality()
        and item.m_szName == target.m_szName and item.Hp == target.Hp and item.MaxHp == target.MaxHp
        and (not perishable(item) or item.RotStartDay == target.RotStartDay)
end

local function canDivide(item)
    -- Native Split initializes the new piece at full health and with a new spoilage clock.
    return item.Hp == item.MaxHp and not perishable(item)
end

local function restore(piece, map, origin)
    if not piece or not piece.IsValid or piece.AtG then return end
    if not map.Things:GetItemAtGrid(origin) then
        piece:SetPostion(origin, false, true, true, true)
    else
        -- The unsplit remainder occupies the origin. Put the fragment on nearby free ground.
        map:DropItem(piece, origin, false, false, true, false, 0, true, false, nil)
    end
end

local function transfer(map, source, count, key, target)
    -- Resolve every entry point before changing the source. DropItem performs the game's
    -- stack transfer, including its spiritual energy and the removal of an emptied source.
    assert(type(map.DropItem) == "function" and type(source.Split) == "function"
        and type(source.SetPostion) == "function" and type(source.PickUp) == "function")
    local origin = source.Key
    local before = target and target.Count
    local whole = count == source.Count
    local quality = not whole and source:GetQuality()
    if quality and quality >= 0 then assert(type(source.SetQuality) == "function") end
    local piece = whole and source or nil
    local ok = pcall(function()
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
        if piece and piece.IsValid and not piece.AtG and manager:FindThingByID(piece.ID) == piece then
            -- DropItem has already credited this many units. Finish only its pending disposal.
            manager:RemoveThing(piece, false, false)
        end
        return true
    end
    restore(piece, map, origin)
    return false
end

local function merge(target, map)
    local ids = map.Things:GetNameItemList(target.def.Name)
    if not ids then return "地图上没有可合并的同类物品。" end
    local snapshot = {}
    for i = 0, ids.Count - 1 do snapshot[#snapshot + 1] = ids[i] end
    local moved, stacks = 0, 0
    for _, id in ipairs(snapshot) do
        if not available(target, map) then break end
        local room = target.def.MaxStack - target.Count
        if room <= 0 then break end
        local item = CS.XiaWorld.ThingMgr.Instance:FindThingByID(id)
        if available(item, map) and compatible(item, target)
            and not map.Things:GetThingAtGrid(item.Key, CS.XiaWorld.g_emThingType.Building) then
            local count = math.min(room, item.Count)
            if (count == item.Count or canDivide(item)) and map:GirdCanDrop(target.Key, count, item.def, false, nil) then
                if not transfer(map, item, count, target.Key, target) then
                    return "已合并 "..moved.." 个。游戏未确认下一堆的转移，已停止。"
                end
                moved, stacks = moved + count, stacks + 1
            end
        end
    end
    if moved == 0 and target.Count < target.def.MaxStack then
        return "没有可合并的物品。需要地面上有另一堆同种、同材料、同品质且空闲的物品。"
    end
    return "从 "..stacks.." 堆合入 "..moved.." 个，当前 "..target.Count.." / "..target.def.MaxStack.."。"
end

local function destination(action, map, key)
    if pending ~= action or action.map ~= map then return false, "该次操作已经结束。" end
    if not available(action.item, map) or action.item.Key ~= action.origin then
        return false, "原物品已被搬走或占用。"
    end
    if action.split and (action.item.Count < 2 or not canDivide(action.item)) then return false, "当前这堆无法拆分。" end
    if not map:KeyVaild(key) or map:IsInDark(key, true) or map.Things:GetItemAtGrid(key)
        or not map:GirdCanDrop(key, action.split and 1 or action.item.Count, action.item.def, false, nil) then
        return false, "请点击另一处可放置物品的空地。"
    end
    return true
end

local function apply(action, map, key)
    local ok, valid, why = pcall(destination, action, map, key)
    if not ok or not valid then
        if pending == action then notify(why or "无法读取这块地。") end
        return
    end
    pending = nil
    local called, done = pcall(transfer, map, action.item, action.split and 1 or action.item.Count, key)
    if not called or not done then notify("游戏未确认物品放置，请检查原位置和目标格。") end
end

function mod:Run(kind, item)
    local ok, message = pcall(function()
        local map = CS.XiaWorld.World.Instance.map
        item = item or world:GetSelectThing()
        if not available(item, map) then return "请先选择一件放在地图上且未被占用的物品。" end
        if kind == "merge" then
            if not stackable(item) then return "该物品不能堆叠。" end
            if item.Count >= item.def.MaxStack then return "选中的目标堆已经满了。" end
            return merge(item, map)
        end
        local split = kind == "split"
        if not split and kind ~= "move" then return "未识别的物品操作。" end
        if split and (not stackable(item) or item.Count < 2 or not canDivide(item)) then
            return "拆分需要至少两个可堆叠的完好物品；易腐物品仅支持整堆移动。"
        end
        local action = {item = item, map = map, origin = item.Key, split = split}
        pending = action
        world:EnterUILuaMode("TableCtrl", {
            KC = "Walkable|InLight", HeadMsg = split and "点击空地放下一个物品" or "点击空地移动整堆",
            Self = action, Check = destination, Apply = apply
        })
    end)
    if not ok then
        pending = nil
        notify("此版本未能完成物品操作。请检查选中物品和目标位置。")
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
    world:EnterUILuaMode("TableCtrl", {
        KC = "Item|InLight", HeadMsg = kind == "merge" and "点击要合入的目标物品堆" or "点击要移动或拆分的地面物品",
        Self = request,
        Check = function(r, m, key)
            if pending == r and m == r.map and m:KeyVaild(key) and available(m.Things:GetItemAtGrid(key), m) then
                return true
            end
            return false, "请选择一堆空闲的地面物品。"
        end,
        Apply = function(r, m, key)
            if pending ~= r or m ~= r.map then return end
            local item = m.Things:GetItemAtGrid(key)
            if not available(item, m) then return end
            pending = nil
            -- The stock picker leaves its mode after Apply returns. Start the next
            -- picker on the next render so its target is still active on touch.
            deferred = {kind = r.kind, map = m, item = item}
        end
    })
end

local function menuAction(kind)
    local map = CS.XiaWorld.World.Instance.map
    local item = world:GetSelectThing()
    local windows = GameMain:GetMod("Windows", true)
    local popup = windows and windows:GetWindow("ModListWindow")
    if popup then popup:Hide() end
    deferred = {kind = kind, map = map, item = onGround(item, map) and item or nil}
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
    if request.item then self:Run(request.kind, request.item) else pickSource(request.kind, request.map) end
end

local function decorate(_, item)
    if not item or not item.IsValid then return end
    for _, b in ipairs(buttons) do
        item:RemoveBtnData(b[1])
        item:AddBtnData(b[1], "res/Sprs/ui/icon_hand", "GameMain:GetMod('TouchStackMove'):Run('"..b[2].."',bind)", b[3], nil)
    end
end

function mod:OnEnter()
    registerMenu()
    GameMain:GetMod("_Event"):RegisterEvent(event, decorate, self)
end
function mod:OnLeave()
    pending, deferred = nil, nil
    GameMain:GetMod("_Event"):UnRegisterEvent(event, self)
end
