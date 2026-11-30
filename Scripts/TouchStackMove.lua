local mod = GameMain:GetMod("TouchStackMove")
local events = GameMain:GetMod("_Event")
local selected = CS.XiaWorld.g_emEvent.SelectItem

local function available(item)
    return item and item.IsValid and item.BeFound and item.InWhoseBag <= 0
        and not item.IsInRemote and not item.LockSelf and item.FreeCount == item.Count
        and not (item.Lock and item.Lock.IsLocked) and not (item.CMDLock and item.CMDLock.IsLocked)
end

local function sourceAt(action, map)
    if not map or not map:KeyVaild(action.origin) then return end
    local item = map.Things:GetItemAtGrid(action.origin)
    if not available(item) or item.ID ~= action.id then return end
    if action.split and (item.Count <= 1 or not item.CanStack) then return end
    return item
end

local function check(action, map, key)
    local item = sourceAt(action, map)
    if not item then return false, "原物品已被移动或占用。" end
    if key == action.origin or not map:KeyVaild(key) or map.Things:GetItemAtGrid(key) then
        return false, "请选择另一处空地。"
    end
    if not map:CheckGridWalkAble(key) or not map:GirdCanDrop(key, action.split and 1 or item.Count, item.def) then
        return false, "无法在此处放置物品。"
    end
    return true
end

local function move(action, map, key)
    if action.done or not check(action, map, key) then return end
    local item = sourceAt(action, map)
    action.done = true
    if action.split then
        local part = item:Split(1)
        if part then map:DropItem(part, key, true) end
    else
        item:PickUp()
        item:SetPostion(key, false, true, true, true)
        item:FixPosition()
    end
end

function mod:Choose(item, split)
    if not available(item) then return end
    if split and (not item.CanStack or item.Count <= 1) then return end
    world:EnterUILuaMode("TableCtrl", {
        KC = "NoBuilding|NoItem|InLight",
        HeadMsg = split and "点选空地放下一个物品" or "点选空地移动整件物品",
        Self = {id = item.ID, origin = item.Key, split = split},
        Check = check, Apply = move
    })
end

function mod:OnEnter()
    events:RegisterEvent(selected, function(_, item)
        if not item or not item.IsValid then return end
        item:RemoveBtnData("移动物品")
        item:RemoveBtnData("拆分一个")
        if not available(item) then return end
        item:AddBtnData("移动物品", "res/Sprs/ui/icon_hand",
            "GameMain:GetMod('TouchStackMove'):Choose(bind, false)", "整件移动到选中的空地。")
        if item.Count > 1 and item.CanStack then
            item:AddBtnData("拆分一个", "res/Sprs/ui/icon_hand",
                "GameMain:GetMod('TouchStackMove'):Choose(bind, true)", "从这堆物品分出一个，保留游戏的原生拆分规则。")
        end
    end, self)
end

function mod:OnLeave()
    events:UnRegisterEvent(selected, self)
end
