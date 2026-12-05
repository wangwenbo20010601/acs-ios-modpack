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

local function nativeNumber(read)
    local ok, value = pcall(function() return number(read()) end)
    if ok and value == value and math.abs(value) < math.huge then return value end
end

local function capacity(item)
    if item.IsFaBao then
        -- ItemThing.MaxLing is zero for most unequipped artifacts. Read the
        -- same base property that the native spirit quench upgrades instead.
        return nativeNumber(function()
            return item.Fabao:GetProperty(CS.XiaWorld.Fight.g_emFaBaoP.MaxLing)
        end)
    end
    return nativeNumber(function() return item.Accommodate end)
end

local function formatValue(value)
    if value == math.floor(value) then return tostring(math.floor(value)) end
    if value > -0.01 and value < 0.01 then return string.format("%.4g", value) end
    return string.format("%.2f", value):gsub("0+$", ""):gsub("%.$", "")
end

local function appendChange(lines, label, before, after, showCurrent)
    if after == nil then return end
    local value = formatValue(after)
    if before ~= nil and before ~= after then
        local previous = formatValue(before)
        if previous == value then
            previous, value = string.format("%.8g", before), string.format("%.8g", after)
        end
        value = previous.." → "..value
    elseif not showCurrent then
        return
    end
    lines[#lines+1] = label.." "..value
end

-- At grade 12 the rank routine may return true without changing anything.
-- The generic SoulCrystal objective accepts either native quench event.
local function embryoObjectives(item, kind)
    local embryo = item.FabaoAcriveData
    local rows = embryo and embryo.Actives
    local pending = {}
    for i = 0, (rows and number(rows.Count) or 0) - 1 do
        local row = rows[i]
        local event = row.def and row.def.eventid
        local types = CS.XiaWorld.FabaoEvenType
        local expected = types[kind == "ling" and "SoulCrystalLing" or "SoulCrystalYou"]
        if event ~= nil and (event == expected or event == types.SoulCrystal) then
            local current, goal = number(row.Count), number(row.GetActiveMax)
            if current < goal then
                pending[#pending + 1] = {row = row, total = current, daily = number(row.CurdayCount), goal = goal}
            end
        end
    end
    return pending
end

local function objectiveChanges(objectives, lines)
    local changed = false
    for _, saved in ipairs(objectives) do
        local total, daily = number(saved.row.Count), number(saved.row.CurdayCount)
        if total > saved.total then
            changed = true
            local goal = "/"..formatValue(saved.goal)
            lines[#lines+1] = "法宝胚进度 "..formatValue(saved.total)..goal.." → "..formatValue(total)..goal
        elseif total == saved.total and daily > saved.daily then
            changed = true
            appendChange(lines, "法宝胚今日进度", saved.daily, daily)
        end
    end
    return changed
end

local function displayName(item)
    local ok, name = pcall(function() return item:GetName() end)
    if ok and type(name) == "string" and name ~= "" then return "「"..name.."」" end
    return ""
end

local function apply(item, kind)
    local recipe = assert(recipes[kind], "未知淬炼方式")
    local map = CS.XiaWorld.World.Instance.map
    if not onGround(item, map) or item.ThingType ~= CS.XiaWorld.g_emThingType.Item then
        return false, "请单选当前地图上可用的地面物品。"
    end
    local count, rate = number(item.Count), number(item.Rate)
    if count < 1 or freeCount(item) ~= count then return false, "物品正被占用。" end
    local lingPower
    if kind == "ling" then
        if number(item.Accommodate) <= 0 then return false, "此物品无法容纳灵气，不能灵淬。" end
        lingPower = number(item.LingPower)
    end
    local objectives = embryoObjectives(item, kind)
    if kind ~= "ling" and rate >= 12 and #objectives == 0 then
        return false, "已达十二品，没有可推进的淬炼条件。"
    end
    local beforeCapacity = capacity(item)
    local beforeFengshui = nativeNumber(function() return item.FSItemState end)
    local countField = kind == "dao" and "DaoPower" or kind == "you" and "YouPower" or "LingPower"
    local beforeLevels = nativeNumber(function() return item[countField] end)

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
    local effect = {}
    local progressed = objectiveChanges(objectives, effect)
    local changed = progressed
    result = result or (count == 1 and item)
    if result and result.IsValid then
        if kind == "ling" then
            changed = number(result.LingPower) > (count == 1 and lingPower or 0) or changed
        else
            changed = number(result.Rate) == rate + 1 or changed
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
    if result and result.IsValid then
        local afterRate = number(result.Rate)
        appendChange(effect, "品阶", rate, afterRate)
        local afterLevels = nativeNumber(function() return result[countField] end)
        appendChange(effect, recipe.label.."层数", beforeLevels, afterLevels)
        local capacityLabel = result.IsFaBao and "法宝基础灵气上限" or "容灵系数"
        appendChange(effect, capacityLabel, beforeCapacity, capacity(result), kind == "ling")
        local state = nativeNumber(function() return result.FSItemState end)
        if state and state > 0 and (beforeFengshui or 0) <= 0 then
            effect[#effect+1] = "已生成镇物，可查看当前镇物效果。"
        end
        if count > 1 and result ~= item then effect[#effect+1] = "已从原堆取出一件淬炼。" end
    end
    local detail = #effect > 0 and "\n"..table.concat(effect, "\n") or ""
    return true, displayName(result or item)..recipe.label.."成功，消耗 1 个"..recipe.name.."。"..detail, result
end

local busy = false
function mod:Apply(item, kind)
    if busy then return false, "正在淬炼物品。" end
    busy = true
    local ok, done, message, result = pcall(apply, item, kind)
    busy = false
    if not ok then return false, "未能完成物品淬炼。"..tostring(done) end
    return done, message, result
end
