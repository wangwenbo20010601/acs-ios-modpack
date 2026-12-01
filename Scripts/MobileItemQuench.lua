local mod = GameMain:GetMod("ACSMobileItemQuench")
local recipes = {
    dao = {label = "道淬", reagent = "Item_God_JieHui", name = "劫灰"},
    you = {label = "幽淬", reagent = "Item_SoulCrystalYou", name = "幽珀"},
    ling = {label = "灵淬", reagent = "Item_SoulCrystalLing", name = "灵珀"}
}

local function number(value)
    if type(value) == "number" then return value end
    assert(value ~= nil, "缺少数值")
    local result = Lib.ToNumber(value)
    assert(type(result) == "number", "无法读取游戏数值")
    return result
end

local function freeCount(item)
    local value = item.FreeCount
    if value == nil and item.Lock then value = item.Lock.FreeCount end
    return number(value)
end

local function onGround(item, map)
    return item and item.IsValid and item.AtG and item.map == map and not item.IsInRemote
        and number(item.InWhoseBag) <= 0 and number(item.InWhoseHand) <= 0
        and not item.LockSelf and not item.CMDLock.IsLocked and freeCount(item) > 0
end

local function findMaterial(map, target, recipe)
    local mgr = CS.XiaWorld.ThingMgr.Instance
    local getObjects = type(mgr.GetThingList) == "function"
    local list
    if getObjects then list = mgr:GetThingList(CS.XiaWorld.g_emThingType.Item, recipe.reagent)
    else list = map.Things:GetNameItemList(recipe.reagent) end
    for i = 0, (list and number(list.Count) or 0) - 1 do
        local item = list[i]
        if not getObjects then item = mgr:FindThingByID(number(item)) end
        if onGround(item, map) and number(item.ID) ~= number(target.ID)
            and item.def.Name == recipe.reagent and number(item.FSItemState) <= 0
            and item.Actable and not item.IsHide
            and number(item.StoryCMD) == 0 and not map:IsInDark(number(item.Key), true) then
            return item, ""
        end
    end
    local storage = map.SpaceRing
    if storage and storage.CanUse and number(storage:GetItemCount(recipe.reagent)) > 0 then
        -- The keyed TakeOut overload puts the reserved unit on the ground near the
        -- target without merging. A rejected quench leaves the actual unit there.
        local items = storage:TakeOut(recipe.reagent, 1, number(target.Key), nil)
        local unit = items and number(items.Count) == 1 and items[0]
        if onGround(unit, map) and number(unit.ID) ~= number(target.ID)
            and unit.def.Name == recipe.reagent and number(unit.Count) == 1 then
            return unit, "取出的"..recipe.name.."留在目标附近。"
        end
        return nil, "未能取得可用的"..recipe.name.."，请检查目标附近及收纳库存。"
    end
    return nil, "需要 1 个可用的"..recipe.name.."。"
end

-- At grade 12 the game's routine always returns true, even on ordinary items.
-- Only a matching, unfinished embryo objective can make progress at that grade.
local function embryoObjectives(item)
    local embryo = item.FabaoAcriveData
    local rows = embryo and embryo.Actives
    local pending = {}
    for i = 0, (rows and number(rows.Count) or 0) - 1 do
        local row = rows[i]
        local event = row.def and row.def.eventid
        local types = CS.XiaWorld.FabaoEvenType
        if event == types.SoulCrystal or event == types.SoulCrystalYou then
            local current = number(row.Count)
            if current < number(row.GetActiveMax) then
                pending[#pending + 1] = {row = row, total = current, daily = number(row.CurdayCount)}
            end
        end
    end
    return pending
end

local function apply(item, kind)
    local recipe = assert(recipes[kind], "未知淬炼方式")
    local map = CS.XiaWorld.World.Instance.map
    if not onGround(item, map) or item.ThingType ~= CS.XiaWorld.g_emThingType.Item then
        return false, "请单选当前地图上可用的地面物品。"
    end
    local count, rate = number(item.Count), number(item.Rate)
    if count < 1 or freeCount(item) ~= count then return false, "物品正被占用。" end
    local objectives, lingPower
    if kind == "ling" then
        if number(item.Accommodate) <= 0 then return false, "此物品无法容纳灵气，不能灵淬。" end
        lingPower = number(item.LingPower)
    elseif rate >= 12 then
        objectives = embryoObjectives(item)
        if #objectives == 0 then return false, "已达十二品，没有可推进的淬炼条件。" end
    end

    local method = kind == "ling" and "DoSoulCrystalLingPowerUp" or "DoSoulCrystalYouPowerUp"
    local native = item[method]
    assert(type(native) == "function", "缺少该物品的原生淬炼接口")
    local reagent, note = findMaterial(map, item, recipe)
    if not reagent then return false, note end
    local debit = reagent.SubCount
    if type(debit) ~= "function" then return false, "此版本无法扣除材料。"..note end
    local before = number(reagent.Count)
    -- Native irate overrides the base chance; the game then adds the world's finite
    -- difficulty modifier before its random roll. Infinity keeps this one roll certain.
    -- The native ref overload returns both success and the actual item (one from a stack).
    local called, success, result
    if kind == "ling" then
        called, success, result = pcall(native, item, item, 100, 1, math.huge)
    else
        called, success, result = pcall(native, item, item, 100, math.huge, 1, 1, kind == "dao" and 1 or 0)
    end
    local changed = false
    result = result or (count == 1 and item)
    if objectives then
        for _, saved in ipairs(objectives) do
            local total = number(saved.row.Count)
            if total > saved.total or (total == saved.total and number(saved.row.CurdayCount) > saved.daily) then
                changed = true
                break
            end
        end
    elseif result and result.IsValid then
        if kind == "ling" then
            changed = number(result.LingPower) > (count == 1 and lingPower or 0)
        else
            changed = number(result.Rate) == rate + 1
        end
    end
    if not changed then
        if not called then return false, "游戏执行"..recipe.label.."时出错。"..tostring(success).."。"..note end
        return false, "未检测到"..recipe.label.."效果。"..note
    end

    local ok, err = pcall(debit, reagent, 1)
    -- SubCount updates the stack and deletes its object if it was the last unit.
    -- An event listener can throw after the native decrement: never debit twice.
    local charged = reagent.IsValid and number(reagent.Count) == before - 1
        or (not reagent.IsValid and before == 1)
    if not charged then
        return false, recipe.label.."已生效，但材料扣除未确认。请检查库存。"..(ok and "" or tostring(err))
    end
    local effect
    if objectives then effect = "法宝胚的淬炼条件已推进。"
    elseif kind == "ling" then effect = item.IsFaBao and "法宝灵气上限提高 5%。" or "容纳灵气的基础加成增加 5。"
    else effect = "品阶 "..rate.." → "..(rate + 1).."。" end
    return true, recipe.label.."成功，消耗 1 个"..recipe.name.."。"..effect
end

local busy = false
function mod:Apply(item, kind)
    if busy then return false, "正在淬炼物品。" end
    busy = true
    local ok, done, message = pcall(apply, item, kind)
    busy = false
    if not ok then return false, "未能完成物品淬炼。"..tostring(done) end
    return done, message
end
