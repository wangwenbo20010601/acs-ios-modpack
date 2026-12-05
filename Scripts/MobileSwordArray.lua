local mod = GameMain:GetMod("ACSMobileSwordArray")
local title = "一键法宝归阵"
local swordArrays = {Building_BigSwordPillar = true, Building_BigSwordPillar_ZiXiao = true}

local function number(value)
    if value ~= nil then return Lib.ToNumber(value) end
end

local function currentMap()
    local game = CS.XiaWorld.World.Instance
    return game and game.map
end

local function isArray(thing, map)
    return map and thing and thing.IsValid and thing.AtG and thing.map == map and thing.IsPlayerThing
        and thing.def and swordArrays[thing.def.Name] and thing.Bag
        and thing.BuildingState == CS.XiaWorld.g_emBuildingState.Working
end

local function limits()
    local windows = GameMain:GetMod("Windows", true)
    local elysium = windows and windows:GetWindow("MakeMeHappy_Window")
    if elysium and elysium.GetGuiZhen then
        local _, rank, power = elysium:GetGuiZhen()
        return number(rank) or 8, number(power) or 50
    end
    return 8, 50
end

local function qualifies(item, map, rank, power, attackPower)
    return item and item.IsValid and item.AtG and item.map == map and item.IsFaBao and item.Fabao
        and item.Actable and not item.InDark and not item.IsEnemyThing and not item.IsInRemote and not item.LockSelf
        and (item.Author == nil or item.Author == "") and number(item.Count) == 1 and number(item.FreeCount) == 1
        and number(item.InWhoseBag) <= 0 and number(item.InWhoseHand) <= 0 and number(item.EquipByWho) <= 0
        and number(item.Rate) <= rank and number(item.Fabao:GetProperty(attackPower)) <= power
        and not item:CheckCommandSingle("Carry", false) and not item:CheckCommandSingle("PutCarry", false)
        and not item:CheckCommandSingle("ZhenCarry", false) and not item:CheckCommandSingle("TradeCarry", false)
end

local function onOriginalTile(item, map, origin)
    return item.IsValid and item.AtG and item.map == map and item.SpaceThing == origin.space
        and number(item.Key) == origin.key and number(item.InWhoseBag) == origin.holder
end

local function restoreOrigin(item, map, owner, origin)
    if not item.IsValid or item.map ~= map then return false end
    if item.AtG then return onOriginalTile(item, map, origin) end
    local holder = number(item.InWhoseBag)
    if holder == owner then
        item.InWhoseBag = origin.holder
    elseif holder ~= origin.holder then
        return false
    end
    local space = origin.space
    if space and not space.CurThing then
        pcall(space.PutInThing, space, item, false)
    elseif not space then
        pcall(map.DropItem, map, item, origin.key, false, false, false, false, 0, false, false, nil)
    end
    return onOriginalTile(item, map, origin)
end

local function insert(bag, item, map, owner)
    local origin = {key = number(item.Key), space = item.SpaceThing, holder = number(item.InWhoseBag)}
    -- AddItem checks capacity before picking up the existing object and then registers its new owner.
    pcall(bag.AddItem, bag, item, nil)
    local checked, present = pcall(bag.ItemInBag, bag, item)
    if not checked then return nil end
    if present then return item.IsValid and not item.AtG and number(item.InWhoseBag) == owner or nil end
    -- An event callback can fail between the native pickup and bag registration.
    local restored, atOrigin = pcall(restoreOrigin, item, map, owner, origin)
    if restored and atOrigin then return false end
end

local function transfer(array)
    local map = currentMap()
    if not isArray(array, map) then return "请先选中本门已完工的护山剑阵。" end
    if array.WaittingItem and array.WaittingItem ~= "" then return "剑阵还有材料待配送，请完工后再试。" end
    local bag, owner = array.Bag, number(array.ID)
    if not owner or owner <= 0 or type(bag.AddItem) ~= "function" or type(bag.ItemInBag) ~= "function" then
        return "当前版本无法确认剑阵的收纳接口。"
    end
    local rank, power = limits()
    local attackPower = CS.XiaWorld.Fight.g_emFaBaoP.AttackPower
    -- A zero anchor performs a map-wide lookup. The result limit is the native Int32 maximum.
    local items = map.Things:FindItems(nil, 0, 2147483647, "FightFaBao", 0, nil, 0, 9999, nil, false, false)
    local candidates = {}
    if items then
        for i = 0, number(items.Count) - 1 do candidates[#candidates + 1] = items[i] end
    end
    local moved, rejected = 0, 0
    for _, item in ipairs(candidates) do
        if currentMap() ~= map or not isArray(array, map) or array.Bag ~= bag then break end
        if qualifies(item, map, rank, power, attackPower) then
            local stored = insert(bag, item, map, owner)
            if stored == nil then
                return ("已将 %d 件法宝直接归阵。有一件法宝的归属未能确认，请核对剑阵和原地。"):format(moved)
            end
            if stored then moved = moved + 1 else rejected = rejected + 1 end
        end
    end
    if moved == 0 and rejected == 0 then
        return ("没有可归阵的地面法宝。当前筛选为品阶不高于 %g、威力不高于 %g。"):format(rank, power)
    end
    local message = ("已将 %d 件法宝直接归入所选剑阵。"):format(moved)
    if rejected > 0 then message = message..("有 %d 件未能归阵，仍在原处。"):format(rejected) end
    return message
end

function mod:Run(array)
    local ok, message = pcall(transfer, array)
    world:ShowMsgBox(ok and message or "归阵未能完成，请核对剑阵中的法宝。", title)
end

local function selectArray(_, thing)
    if isArray(thing, currentMap()) then
        GameMain.ACSAddAction(thing, title, "res/Sprs/ui/icon_luru01",
            "GameMain:GetMod('ACSMobileSwordArray'):Run(bind)",
            "按极乐设置的品阶和威力直接归入闲置法宝。法宝入阵后无法取出。")
    end
end

function mod:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectBuilding, selectArray, self)
end

function mod:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectBuilding, self)
end
