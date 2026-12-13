local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("TouchStackMove")
local event = CS.XiaWorld.g_emEvent.SelectItem
local pending
local bulk, lastSingle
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

local function enableDungStacks(def)
    if def and def.Name == "Item_Shit" and numberField(def, "MaxStack") < 9999 then
        local limits=GameMain:GetMod("ACSStackLimits",true)
        if limits and type(limits.DungLimit)=="function" and limits:DungLimit()<9999 then return end
        def.MaxStack = 9999
        assert(numberField(def, "MaxStack") == 9999, "无法调整普通粪便的堆叠上限")
    end
end

local function loadDungDefinition()
    local mgr = CS.XiaWorld.ThingMgr.Instance
    if mgr and type(mgr.GetDef) == "function" then
        enableDungStacks(mgr:GetDef(CS.XiaWorld.g_emThingType.Item, "Item_Shit", false))
    end
end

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
        and (type(item.CheckCommandSingle) ~= "function" or not item:CheckCommandSingle("PutCarry", false))
end

local function stackable(item)
    local def = item.def
    if def.Name == "Item_Shit" then
        enableDungStacks(def)
        if item.IsFabaoEmbryo or numberField(item, "Rate") ~= numberField(def, "Rate")
            or numberField(item, "Hp") <= 0 then return false end
    elseif def.Name == "Item_DragonShit" or (item.TagData
        and numberValue(item.TagData:CheckTag("_SHIT", 0, 999), "_SHIT") > 0) then
        return false
    end
    return item.CanStack and numberField(def, "MaxStack") > 1 and not item.IsArt
        and not item.IsFaBao and not item.IsRent and numberField(item, "Bind2Npc") <= 0
        and numberField(item, "TaskFlag") == 0 and not item.IsEsoterica and not item.IsFish
end

local function perishable(item)
    local rot = item.def.Item.Rot
    return rot and numberField(rot, "RotSpeed") ~= 0
end

-- Only conventional finished meals can change recipe on merge. Raw meat,
-- grains, medicinal fruit preserves and failed (potentially harmful) meals
-- retain the existing same-item matching rules.
local mealNames = {"Item_HomeFood", "Item_DeliciousFood", "Item_DelicacyFood", "Item_Jerky", "Item_Cake", "Item_Jiaozi"}
local meals = {}
for _, name in ipairs(mealNames) do meals[name] = true end

local function compatible(item, target)
    if numberField(item, "ID") == numberField(target, "ID") or not stackable(item) then return false end
    if meals[target.def.Name] and meals[item.def.Name] then
        return not target.IsFabaoEmbryo and not item.IsFabaoEmbryo and perishable(item) and perishable(target)
            and numberField(item, "Hp") > 0 and numberField(target, "Hp") > 0
    end
    return item.def.Name == target.def.Name
        and item.StuffDef == target.StuffDef and numberField(item, "Rate") == numberField(target, "Rate")
        and item.ElementKind == target.ElementKind and numberValue(item:GetQuality(), "GetQuality") == numberValue(target:GetQuality(), "GetQuality")
        and numberField(item, "MaxHp") == numberField(target, "MaxHp")
        and (item.def.Name == "Item_Shit" or item.m_szName == target.m_szName)
        and (numberField(item, "Hp") == numberField(target, "Hp")
            or (perishable(item) and numberField(item, "Hp") > 0 and numberField(target, "Hp") > 0))
end

local function canDivide(item)
    -- Native Split initializes a new piece at full health.
    return numberField(item, "Hp") == numberField(item, "MaxHp")
        or (perishable(item) and numberField(item, "Hp") > 0)
end

local function near(actual, requested)
    return math.abs(actual - requested) <= math.max(0.0001, math.abs(requested) * 0.000001)
end

local function copyNumber(item, field, value)
    -- Hp and RotStartDay have nonpublic native setters.
    if xlua and type(xlua.access) == "function" then
        xlua.access(item, field, value)
    else
        item[field] = value
    end
    local actual, requested = numberField(item, field), numberValue(value, field)
    -- Cross-recipe condition can be fractional; the native Hp setter is a float.
    assert(actual == requested or ((field == "Hp" or field == "LingV" or field == "RotStartDay")
        and near(actual, requested)),
        "无法写入 "..field)
end

local function spaceAt(map, key)
    local kind = CS.XiaWorld.g_emThingType.Space
    if kind then return map.Things:GetThingAtGrid(key, kind) end
end

local function storageSpace(space)
    local area = space and space.ParentArea
    return area and area.def and numberField(area.def, "IsStorage") > 0
end

-- The native ground drop and warehouse entry update map indexes, effects,
-- ownership and reservations. Use the native entry point for the destination.
local function place(piece, map, key, space)
    local ok, why
    if storageSpace(space) then
        assert(not space.CurThing, "目标仓位已经有物品")
        local id, count = numberField(piece, "ID"), numberField(piece, "Count")
        ok, why = pcall(space.PutInThing, space, piece, false)
        local function registered()
            return numberValue(space.Lock:GetOwerCout(id), "仓格预约数量") == count
        end
        if space.CurThing == piece and piece.SpaceThing == space and onGround(piece, map)
            and numberField(piece, "Key") == key then
            if not registered() then
                pcall(space.UpdateLock, space)
                ok = false
            end
            if registered() then
                if not ok and numberField(space.Lock, "FreeCount") == 0 then
                    space.ParentArea:SpaceFull(space)
                end
                return
            end
        end
        -- PutInThing changes both references before placing the item. Release
        -- a partially attached slot so the caller can restore the source.
        if space.CurThing == piece then
            if piece.AtG and numberField(piece, "Key") == key then
                pcall(piece.PickUp, piece)
            else
                pcall(space.PickOutThing, space, count)
            end
            assert(space.CurThing ~= piece and piece.SpaceThing ~= space, "仓位状态无法恢复")
        end
        error(ok and "仓库未登记物品" or why or "无法放入仓位")
    else
        ok, why = pcall(map.DropItem, map, piece, key, false, false, false, false, 0, false, false, nil)
    end
    assert(onGround(piece, map) and numberField(piece, "Key") == key, ok and "未能在指定格放下物品" or why)
end

local function restore(piece, map, origin)
    if not piece or not piece.IsValid or piece.AtG then return end
    if not itemAt(map, origin) then
        place(piece, map, origin, spaceAt(map, origin))
    else
        -- The unsplit remainder occupies the origin. Put the fragment on nearby free ground.
        map:DropItem(piece, origin, false, false, true, false, 0, true, false, nil)
    end
end

local privateThingEnabled
local function exposeThingFields()
    if not privateThingEnabled and xlua and type(xlua.private_accessible) == "function" then
        privateThingEnabled = pcall(xlua.private_accessible, CS.XiaWorld.Thing)
    end
end

local function privateValue(item, field)
    if xlua and type(xlua.access) == "function" then
        local ok, value = pcall(xlua.access, item, field)
        if ok and value ~= nil then return value end
    end
    exposeThingFields()
    local ok, value = pcall(function() return item[field] end)
    if ok then return value end
end

local function captureLingEffects(item)
    local handles = {}
    local primary = privateValue(item, "m_cLingAddSource")
    if primary then handles[#handles+1] = primary end
    pcall(function()
        local extra = privateValue(item, "lstExtraMapEffect")
        local kinds = CS.XiaWorld.g_emMapEffectKind
        if not extra or not kinds then return end
        for i = 0, numberField(extra, "Count") - 1 do
            local effect = extra[i]
            if effect and effect ~= primary and (effect.kind == kinds.Ling or effect.kind == kinds.LingAddion) then
                handles[#handles+1] = effect
            end
        end
    end)
    return handles
end

local function clearPickupHighlight(item)
    -- Native PickUp clears ElementSource before deselecting. Selected(false)
    -- needs that source to recycle the separate, ground-positioned ElementArea.
    if item.IsSelected then pcall(function() item:Selected(false) end) end
    -- A prior deselect with the feng shui display off can also leave this
    -- item's sprite attached. Hide only that sprite while we still own it.
    local overlay = privateValue(item, "ElementArea")
    if overlay then pcall(function() overlay:SetActive(false) end) end
end

local function closeDonorIndicators(view)
    if not view then return end
    -- PickUp releases the native ItemView into a pool. Before that point the
    -- view still belongs to this donor, even if the picker will redraw immediately.
    pcall(function() view:HideItemRay() end)
    pcall(function()
        if view.ViewHelper then view.ViewHelper:CloseShowFengshui() end
    end)
end

local lingOverlay
local function finishLingMerge(map, handles, sourceKey, targetKey)
    if handles then
        for _, aura in ipairs(handles) do pcall(function() map.Effect:RemoveEffectSource(aura) end) end
    end
    if not lingOverlay or lingOverlay.map ~= map then lingOverlay = {map=map, keys={}} end
    lingOverlay.keys[sourceKey], lingOverlay.keys[targetKey] = true, true
end

local function flushMergedLingOverlay()
    local updated = lingOverlay
    lingOverlay = nil
    if not updated or CS.XiaWorld.World.Instance.map ~= updated.map then return end
    -- Repaint changed pixels from the actual map, preserving ambient and nearby
    -- sources. This is the native LingMapData draw pass's opacity formula.
    pcall(function()
        local renderer = CS.MapRender.Instance
        local texture = renderer and renderer.lingrender
        if not texture or not GridMgr then return end
        local map = updated.map
        for key in pairs(updated.keys) do
            local p = GridMgr:Key2P(key)
            local alpha = 0
            if map:IsInLight(key) then alpha = math.min(200, math.max(0, numberValue(map:GetLing(key), "地块灵气"))) / 500 end
            texture:SetPixel(numberValue(p[0], "x"), numberValue(p[1], "y"), CS.UnityEngine.Color(0, 0, 0, alpha))
        end
        texture:Apply()
    end)
end

local function setLing(item, value)
    local current = numberField(item, "LingV")
    if near(current, value) then return true end
    -- Merging accounts for existing item qi. AddLing also records regeneration
    -- and invokes AddLingCallback, which is inappropriate for a stack transfer.
    if pcall(copyNumber, item, "LingV", value) then return true end
    exposeThingFields()
    local written = pcall(function() item.LingV = value end)
    if written and near(numberField(item, "LingV"), value) then return true end
    return pcall(function()
        local callback = item.AddLingCallback
        local accumulator = privateValue(item, "LingOffsetTempS")
        local delta = value - numberField(item, "LingV")
        if callback then item.AddLingCallback = nil end
        local ok, err = pcall(item.AddLing, item, delta, 0)
        if callback then item.AddLingCallback = callback end
        if accumulator ~= nil then pcall(copyNumber, item, "LingOffsetTempS", accumulator) end
        assert(near(numberField(item, "LingV"), value), ok and "无法写入所需灵气" or err)
    end)
end

-- Use the same native count, ling and disposal operations as Map.DropItem,
-- but address this exact stack. DropItem itself can search surrounding tiles.
local function credit(target, piece, count, manager, keepHigher)
    local before = numberField(target, "Count")
    local original = numberField(target, "LingV")
    local incoming = numberField(piece, "LingV")
    local desired = keepHigher and math.max(original, incoming) or original + incoming
    -- Item MaxLing can be independent of Count and can differ across recipes.
    local cap = target.MaxLing
    if cap ~= nil then desired = math.max(original, math.min(desired, numberValue(cap, "MaxLing"))) end
    local _, why = pcall(target.ChangeCount, target, before + count, false)
    if numberField(target, "Count") ~= before + count then error(why or "目标堆数量未增加") end
    -- An event listener may throw after ChangeCount has applied the change.
    -- Carry on exactly once if its postcondition holds.
    local added, reason = setLing(target, desired)
    if not added then
        setLing(target, original)
        pcall(target.ChangeCount, target, before, false)
        error(not added and reason or "目标堆无法写入所需灵气")
    end
    manager:RemoveThing(piece, true, false)
    assert(not piece.IsValid or manager:FindThingByID(numberField(piece, "ID")) ~= piece, "来源物品仍存在")
end

local function transfer(map, source, count, key, target, space, harvest)
    -- Resolve required bridge methods before picking up or splitting the donor.
    local origin = numberField(source, "Key")
    local before = target and numberField(target, "Count")
    local whole = count == numberField(source, "Count")
    local manager = CS.XiaWorld.ThingMgr.Instance
    local auras = target and whole and captureLingEffects(source)
    local view = target and whole and source.View
    if target then
        assert(type(target.ChangeCount) == "function" and type(target.AddLing) == "function"
            and type(manager.RemoveThing) == "function", "缺少定向合堆接口")
        numberField(source, "LingV")
        numberField(target, "LingV")
    end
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
        local writable = pcall(copyNumber, source, "RotStartDay", expiry)
        if not writable then return false, "此版本无法保留物品的保鲜时间，原堆未拆分。" end
    end
    local dung = not whole and source.def.Name == "Item_Shit"
    local condition = expiry ~= nil and numberField(source, "Hp") < numberField(source, "MaxHp") and source.Hp
    if condition and not pcall(copyNumber, source, "Hp", condition) then
        return false, "此版本无法保留物品的腐朽程度，原堆未拆分。"
    end
    local piece = whole and source or nil
    local ok, err = pcall(function()
        if whole then
            clearPickupHighlight(source)
            closeDonorIndicators(view)
            source:PickUp()
        else
            piece = source:Split(count, false)
            assert(piece and piece ~= source and numberField(piece, "Count") == count)
            if quality >= 0 then piece:SetQuality(quality) end
            if dung and source.Author and piece.Author ~= source.Author then piece.Author = source.Author end
            if condition then copyNumber(piece, "Hp", condition) end
            if expiry ~= nil then
                copyNumber(piece, "RotStartDay", expiry)
                assert(piece.StuffDef == source.StuffDef and numberField(piece, "Hp") == numberField(source, "Hp")
                    and numberField(piece, "Rate") == numberField(source, "Rate")
                    and numberValue(piece:GetQuality(), "GetQuality") == quality, "拆出的食物状态与原堆不同")
            end
        end
        if target then
            assert(itemAt(map, key) == target and available(target, map) and compatible(piece, target)
                and numberField(target, "Count") == before, "目标堆已变动")
            credit(target, piece, count, manager, true)
        elseif harvest and not space then
            -- The no-carry branch of DropItem calls SetPostion with these flags
            -- after a nearby-tile search. Harvest delivery owns one exact cell.
            assert(not itemAt(map, key) and not storageSpace(spaceAt(map, key))
                and map:GirdCanDrop(key, count, piece.def, false, nil), "目标格已经变化")
            local placed, cause = pcall(piece.SetPostion, piece, key, false, true, true, true)
            assert(onGround(piece, map) and numberField(piece, "Key") == key, placed and "未能放到指定格" or cause)
        else
            place(piece, map, key, space)
        end
    end)
    if ok then
        if target then finishLingMerge(map, auras, origin, key) end
        return true, piece
    end
    -- A native callback can report an error after it has already consumed a piece.
    -- Never replay a transfer or restore an item whose units are now in the target.
    if target and numberField(target, "Count") == before + count then
        local manager = CS.XiaWorld.ThingMgr.Instance
        if piece and piece.IsValid and manager:FindThingByID(numberField(piece, "ID")) == piece then
            if piece.AtG or numberField(piece, "Count") ~= count then return false, "目标已收到物品，但来源状态不明，请核对两堆数量" end
            -- The original recipient already holds these units. Finish only the pending disposal.
            manager:RemoveThing(piece, true, false)
            if piece.IsValid and manager:FindThingByID(numberField(piece, "ID")) == piece then
                return false, "目标已收到物品，原堆未能销毁，请核对数量。"
            end
        end
        if target then finishLingMerge(map, auras, origin, key) end
        return true
    end
    if target and numberField(target, "Count") ~= before then
        return false, "目标数量发生部分变化，请核对两堆数量"
    end
    if (target or expiry ~= nil or harvest) and piece and piece ~= source and piece.IsValid and not piece.AtG
        and numberField(piece, "Count") == count and numberField(source, "Count") == sourceCount - count
        and groundItem(source, map) and numberField(source, "Key") == origin then
        -- Put the fragment back into its original stack (including its ling).
        -- Native combine keeps that stack's original expiration and condition.
        if target or harvest then
            pcall(credit, source, piece, count, manager)
        else
            pcall(map.DropItem, map, piece, origin, false, false, false, false, 0, false, true, nil)
        end
        if numberField(source, "Count") == sourceCount then
            local manager = CS.XiaWorld.ThingMgr.Instance
            if piece.IsValid and not piece.AtG and manager:FindThingByID(numberField(piece, "ID")) == piece then
                manager:RemoveThing(piece, true, false)
            end
            return false, err
        end
        if numberField(source, "Count") ~= sourceCount - count then return false, "原堆数量有变化，请核对拆分结果。" end
    end
    restore(piece, map, origin)
    return false, err
end

local function matchingIds(map, name)
    local snapshot, missing = {}, {}
    local manager, kind = CS.XiaWorld.ThingMgr.Instance, CS.XiaWorld.g_emThingType.Item
    local function append(recipe)
        -- Some builds expose GetThingList(type,name) but return nil for
        -- items. The map index contains IDs, while manager lists hold objects.
        local ids = type(map.Things.GetNameItemList) == "function" and map.Things:GetNameItemList(recipe)
        if ids then
            for i = 0, numberField(ids, "Count") - 1 do snapshot[#snapshot + 1] = numberValue(ids[i], "ID") end
            return
        end
        local ok, items = pcall(manager.GetThingList, manager, kind, recipe)
        if not ok or not items or numberField(items, "Count") == 0 then missing[recipe] = true; return end
        for i = 0, numberField(items, "Count") - 1 do
            local item = items[i]
            if item and item.IsValid and item.map == map and item.def.Name == recipe then
                snapshot[#snapshot + 1] = numberField(item, "ID")
            end
        end
    end
    append(name)
    if meals[name] then
        for _, recipe in ipairs(mealNames) do
            if recipe ~= name then append(recipe) end
        end
    end
    if next(missing) and type(manager.GetThingList) == "function" then
        local ok, items = pcall(manager.GetThingList, manager, kind)
        if ok and items then
            for i = 0, numberField(items, "Count") - 1 do
                local item = items[i]
                if item and item.IsValid and item.map == map and missing[item.def.Name] then
                    snapshot[#snapshot + 1] = numberField(item, "ID")
                end
            end
        end
    end
    return snapshot
end

local function stackRoom(item)
    local limit = numberField(item.def, "MaxStack")
    local room = limit - numberField(item, "Count")
    local space = item.SpaceThing
    if storageSpace(space) then
        assert(space.CurThing == item and space.Lock, "该仓位没有登记所选物品")
        room = math.min(room, numberField(space.Lock, "FreeCount"))
    end
    return room
end

local function keepFreshness(target)
    return perishable(target) and target.def.Name ~= "Item_Shit"
        and (meals[target.def.Name] or target.def.Item.Food ~= nil)
end

local function mergePortion(map, item, count, target, key, aging, keepFresh)
    local before = numberField(target, "Count")
    -- RotStartDay is time remaining before decay. A higher value
    -- means longer preservation. Compare durability as a proportion
    -- when the recipes have different native maximum values.
    local oldExpiry, oldHp
    if aging then
        local expiry = numberField(item, "RotStartDay")
        local targetExpiry = numberField(target, "RotStartDay")
        if (keepFresh and expiry > targetExpiry) or (not keepFresh and expiry < targetExpiry) then
            oldExpiry = target.RotStartDay
            if not pcall(copyNumber, target, "RotStartDay", item.RotStartDay) then
                return false, "无法写入保鲜时间，相应物品留在原处。"
            end
        end
        local hp = item.Hp
        if meals[target.def.Name] and numberField(item, "MaxHp") ~= numberField(target, "MaxHp") then
            hp = numberField(target, "MaxHp") * numberField(item, "Hp") / numberField(item, "MaxHp")
        end
        local condition = numberValue(hp, "Hp")
        local targetCondition = numberField(target, "Hp")
        if (keepFresh and condition > targetCondition) or (not keepFresh and condition < targetCondition) then
            oldHp = target.Hp
            if not pcall(copyNumber, target, "Hp", hp) then
                if oldExpiry then copyNumber(target, "RotStartDay", oldExpiry) end
                return false, "无法保留物品的腐朽程度，本次转移已停止。"
            end
        end
    end
    local called, done, err = pcall(transfer, map, item, count, key, target)
    if not called or not done then
        if not called then err = done end
        if numberField(target, "Count") == before then
            if oldHp then copyNumber(target, "Hp", oldHp) end
            if oldExpiry then copyNumber(target, "RotStartDay", oldExpiry) end
        end
        return false, err
    end
    return true
end

local function merge(target, map, selectedIds, job)
    local snapshot = selectedIds or matchingIds(map, target.def.Name)
    local moved, stacks = 0, 0
    local aging = perishable(target)
    local dung = target.def.Name == "Item_Shit"
    local keepFresh = keepFreshness(target)
    local key = numberField(target, "Key")
    if map.Things:GetThingAtGrid(key, CS.XiaWorld.g_emThingType.Building) then
        return "请选未放在建筑上的目标物品堆。"
    end
    for index = 1, #snapshot do
        if job then job.step() end
        local id = snapshot[index]
        if not available(target, map) or numberField(target, "Key") ~= key then
            return "目标堆已离开所选格或被占用，已合入 "..moved.." 个，操作已停止。"
        end
        local room = stackRoom(target)
        if room <= 0 then break end
        local item = groundItem(CS.XiaWorld.ThingMgr.Instance:FindThingByID(id), map)
        if available(item, map) and compatible(item, target)
            and not map.Things:GetThingAtGrid(numberField(item, "Key"), CS.XiaWorld.g_emThingType.Building) then
            local count = math.min(room, numberField(item, "Count"))
            if count == numberField(item, "Count") or canDivide(item) then
                local done, err = mergePortion(map, item, count, target, key, aging, keepFresh)
                if not done then
                    if job then error(failure("转移下一堆", err), 0) end
                    return "已合并 "..moved.." 个。"..failure("转移下一堆", err)
                end
                if job then job.moved = job.moved + count end
                moved, stacks = moved + count, stacks + 1
            end
        end
    end
    if moved == 0 and stackRoom(target) > 0 then
        local requirements = meals[target.def.Name] and "可堆叠、未占用的普通成品饭食"
            or (aging and "同种、同主料、同品阶品质且空闲" or "同种、同主料、同品阶品质、同耐久且空闲")
        return "没有可合并的物品。需要另一堆"..requirements.."的地面物品。灵气不同可以合并。"
    end
    local location = "所选物品原格"
    local ok, coords = pcall(function()
        local p = GridMgr:Key2P(key)
        return numberValue(p[0], "x")..", "..numberValue(p[1], "y")
    end)
    if ok then location = location.."（"..coords.."）" end
    local result = location.."从 "..stacks.." 堆合入 "..moved.." 个，当前 "..numberField(target, "Count").." / "..numberField(target.def, "MaxStack").."。"
    if stackRoom(target) <= 0 then result = result.." 目标堆已满。" end
    if aging then
        local preservation = keepFresh and "保留较长保鲜时间和较高耐久" or "保留较短保鲜时间和较低耐久"
        result = result..string.format(" 耐久 %.1f，%s。合并后总灵气 %.2f。", numberField(target, "Hp"), preservation, numberField(target, "LingV"))
    end
    if dung and moved > 0 then result = result.." 粪便保留目标堆的名称。" end
    if meals[target.def.Name] and moved > 0 then
        result = result.." 成品饭食统一为目标堆的菜名、食材、品阶与食用效果。"
    end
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

local function beginMerge(ids, map, target)
    local key = numberField(target, "Key")
    if not available(target, map) or not stackable(target) then
        notify("所选目标堆不可用或已满，其余物品留在原处。")
        return
    end
    if stackRoom(target) <= 0 then
        notify("所选目标堆已满，其余物品留在原处。")
        return
    end
    pending = nil
    local job, budget = {map = map, moved = 0}, 0
    job.step = function()
        budget = budget + 1
        if budget > 40 then budget = 1; coroutine.yield() end
    end
    job.thread = coroutine.create(function()
        if not available(target, map) or numberField(target, "Key") ~= key then return "目标堆已变动，合并已取消。" end
        return merge(target, map, ids, job)
    end)
    bulk = job
end

-- Only a confirmed, individually selected object can establish an anchor.
-- CurSelectThing is the first list entry even after an unanchored box select.
local function observeSelection(map, selection)
    local count = selection and numberField(selection, "Count") or 0
    if count < 2 then
        local item = count == 1 and selection[0]
        if item and item.IsValid and item.AtG and item.ThingType == CS.XiaWorld.g_emThingType.Item and item.map == map then
            lastSingle = item
        else
            lastSingle = nil
        end
    end
end

function mod:MergeSelected(ids, map)
    if bulk then notify("正在合并上次选中的物品。"); return end
    if map ~= CS.XiaWorld.World.Instance.map or not ids or #ids < 2 then
        notify("请在当前地图选择至少两堆地面物品。"); return
    end
    local members = {}
    for _, id in ipairs(ids) do members[id] = true end
    if lastSingle and lastSingle.IsValid and lastSingle.map == map and members[numberField(lastSingle, "ID")] then
        beginMerge(ids, map, lastSingle)
        return
    end
    local request = {}
    pending = request
    local function targetAt(m, k)
        if request ~= pending or map ~= m or map ~= CS.XiaWorld.World.Instance.map or not validKey(m, k) then return end
        local item = itemAt(m, k)
        if item and members[numberField(item, "ID")] and available(item, m) and stackable(item) then return item end
    end
    world:EnterUILuaMode("TableCtrl", {
        KC = "Item|InLight", HeadMsg = "点框选范围内要保留的那一堆，物品将合入该格", Self = request,
        Check = function(_, m, k)
            local ok, target = pcall(targetAt, m, k)
            if ok and target then return true end
            return false, "请点刚才选中的一堆可堆叠物品。"
        end,
        Apply = function(_, m, k)
            if pending ~= request then return end
            local ok, err = pcall(function()
                local target = targetAt(m,k)
                pending = nil
                if target then beginMerge(ids, m, target) else notify("目标堆已变化，请重新框选。") end
            end)
            if not ok then pending = nil; notify(failure("选择合并目标", err)) end
        end
    })
end

local function destination(action, map, key)
    if pending ~= action or action.map ~= map then return false, "该次操作已经结束。" end
    if not available(action.item, map) or numberField(action.item, "Key") ~= action.origin then
        return false, "原物品已被搬走或占用。"
    end
    if action.split and (numberField(action.item, "Count") < 2 or not canDivide(action.item)) then return false, "当前这堆无法拆分。" end
    key = numberValue(key, "目标格")
    local count = action.split and 1 or numberField(action.item, "Count")
    if key == action.origin or not validKey(map, key) or map:IsInDark(key, true) then
        return false, "请点击另一处可放置物品的空地或仓位。"
    end
    local space = spaceAt(map, key)
    local occupant = itemAt(map, key)
    if storageSpace(space) then
        if not space.IsValid or space.CurThing ~= occupant or not space.Lock or numberField(space.Lock, "FreeCount") < count
            or numberField(action.item.def, "MaxStack") < count
            or (space.def and numberField(space.def, "MaxStack") < count)
            or (not occupant and numberField(space.Lock, "LockCount") > 0) then
            return false, "该仓位已经占用，或没有足够的容量。"
        end
        local area = space.ParentArea
        if type(area.CheckItemVaild) == "function" and not area:CheckItemVaild(action.item) then
            return false, "仓库当前筛选不接收这种物品。"
        end
        if occupant and (action.split or occupant.def.Name ~= action.item.def.Name
            or not available(occupant, map) or not compatible(action.item, occupant)) then
            return false, "请选择空仓位或同种且可继续堆叠的仓位。"
        end
        if occupant and (occupant.SpaceThing ~= space or stackRoom(occupant) < count
            or numberValue(space.Lock:GetOwerCout(numberField(occupant, "ID")), "仓格预约数量")
                ~= numberField(occupant, "Count")) then
            return false, "该仓位未正确登记目标堆，或放不下整堆。"
        end
        if map.Things:GetThingAtGrid(key, CS.XiaWorld.g_emThingType.Building) then
            return false, "请点未被建筑占用的普通仓位。"
        end
    elseif occupant or not map:GirdCanDrop(key, count, action.item.def, false, nil) then
        return false, "请点击另一处可放置物品的空地。"
    end
    return true, nil, space, occupant
end

local function syncReceivedSpace(space, item)
    local total, owner = numberField(item, "Count"), numberField(item, "ID")
    if numberValue(space.Lock:GetOwerCout(owner), "仓格预约数量") ~= total then
        space:UpdateLock()
        assert(numberValue(space.Lock:GetOwerCout(owner), "仓格预约数量") == total, "仓位未同步物品数量")
    end
    if numberField(space.Lock, "FreeCount") == 0 then space.ParentArea:SpaceFull(space) end
end

local function claimedHaul(item)
    local order = type(item.CheckCommandSingle) == "function" and item:CheckCommandSingle("Carry", false)
    return order and (order.HaveLocked or order.IsLocked or order.OnlyWorkOn)
end

-- Probe a single cell. The caller supplies the source observed during harvest
-- and a particular warehouse (or nil for loose ground); no map-wide item search.
local function harvestCell(map, source, key, area)
    key = numberValue(key, "收获目标格")
    if not map or CS.XiaWorld.World.Instance.map ~= map or not available(source, map) or claimedHaul(source)
        or not validKey(map, key) or key == numberField(source, "Key") or map:IsInDark(key, true)
        or map.Things:GetThingAtGrid(key, CS.XiaWorld.g_emThingType.Building) then return 0 end
    assert(CS.XiaWorld.g_emThingType.Space, "此版本无法识别仓位")
    local space, target = spaceAt(map, key), itemAt(map, key)
    local room = numberField(source.def, "MaxStack")
    if target then
        if target.def.Name ~= source.def.Name or not available(target, map) or claimedHaul(target) or not stackable(target)
            or not compatible(source, target) then return 0, target end
        room = stackRoom(target)
    end
    if area then
        if not storageSpace(space) or space.ParentArea ~= area or not space.IsValid
            or space.CurThing ~= target or not space.Lock or not area:CheckItemVaild(source) then return 0, target end
        local reserved = numberField(space.Lock, "LockCount")
        if target then
            if (space.LockThingDef and space.LockThingDef ~= source.def) or target.SpaceThing ~= space
                or numberValue(space.Lock:GetOwerCout(numberField(target,"ID")), "仓位所有者数量")
                ~= numberField(target, "Count") then return 0, target end
        elseif reserved > 0 or space.LockThingDef then
            return 0, target
        end
        room = math.min(room, numberField(space.Lock,"FreeCount"),
            numberField(space.def,"MaxStack") - (target and numberField(target, "Count") or 0))
    elseif storageSpace(space) or (target and storageSpace(target.SpaceThing)) then
        return 0, target
    end
    local total = numberField(source, "Count")
    local units = math.min(total, room)
    if units < 1 or (units < total and (not stackable(source) or not canDivide(source))) then return 0, target end
    if not area and not target and not map:GirdCanDrop(key, units, source.def, false, nil) then return 0 end
    return units, target, area and space or nil
end

-- Reuse a destination scan only for ordinary interchangeable harvest
-- stacks. Locks, area acceptance and quantity changes are checked again by
-- harvestCell before every actual deposit.
function mod:HarvestProfile(map, source, area)
    if not available(source, map) or claimedHaul(source) or (area and not area:CheckItemVaild(source)) then
        return false
    end
    if not stackable(source) or not canDivide(source) then return nil end
    return table.concat({source.def.Name, tostring(source.StuffDef), numberField(source, "Rate"),
        tostring(source.ElementKind), numberValue(source:GetQuality(), "GetQuality"),
        numberField(source, "MaxHp"), perishable(source) and 0 or numberField(source, "Hp"),
        tostring(source.m_szName)}, "\0")
end

function mod:HarvestCapacity(map, source, key, storageArea)
    local ok, room, target = pcall(harvestCell, map, source, key, storageArea)
    if not ok then return 0, false end
    return room, target ~= nil
end

local function depositHarvest(map, source, key, area, maxUnits)
    key = numberValue(key, "收获目标格")
    local units, target, space = harvestCell(map, source, key, area)
    if maxUnits ~= nil then units = math.min(units, math.floor(numberValue(maxUnits, "收获数量"))) end
    if units <= 0 then return 0, "目标格不可用或没有容量。" end
    local original, origin = numberField(source, "Count"), numberField(source, "Key")
    if units < original and (not stackable(source) or not canDivide(source)) then
        return 0, "当前物品状态不允许只拆出收获数量。"
    end
    local done, result
    local before = target and numberField(target, "Count") or 0
    if target then
        done, result = mergePortion(map, source, units, target, key, perishable(target), keepFreshness(target))
    else
        done, result = transfer(map, source, units, key, nil, space, true)
    end
    local received = itemAt(map, key)
    if not received or received ~= (target or result) or numberField(received, "Count") ~= before + units then
        return 0, done and "未确认指定格的收获数量。" or result
    end
    if not done then return units, result end
    if units < original and (not onGround(source,map) or numberField(source, "Key") ~= origin
        or numberField(source, "Count") ~= original-units) then
        return units, "收获已送达，来源余量有变化。"
    end
    if target and space then
        local synced, why = pcall(syncReceivedSpace, space, target)
        if not synced then return units, failure("登记已送达的仓储数量", why) end
    elseif not target and type(received.CheckCommandSingle) == "function" then
        -- A new harvest pile may carry the unclaimed hauling order created by
        -- native harvesting. Leave a prior destination pile's orders alone.
        local cleaned, why = pcall(function()
            local order = received:CheckCommandSingle("Carry", false)
            if order and order.HaveLocked == false and not order.IsLocked and not order.OnlyWorkOn then
                received:RemoveCommand("Carry", false)
            end
        end)
        if not cleaned then return units, failure("清理已送达物品的搬运指令", why) end
    end
    return units
end

function mod:DepositHarvest(map, source, key, storageArea, maxUnits)
    local ok, units, why = pcall(depositHarvest, map, source, key, storageArea, maxUnits)
    if ok then return units, why end
    return 0, failure("转移收获物", units)
end

local function moveIntoOccupiedSpace(item, map, space, target)
    local id = numberField(item, "ID")
    local total = numberField(target, "Count") + numberField(item, "Count")
    -- Native PutInThing combines occupied cells by adding qi. The selected
    -- stack merge preserves freshness and the highest qi while ChangeCount
    -- keeps the existing warehouse ownership and quantity reservations.
    local message = merge(target, map, {id})
    if numberField(target, "Count") == total and not onGround(item, map) then
        syncReceivedSpace(space, target)
    end
    return message
end

local function apply(action, map, key)
    local ok, valid, why, space, occupant = pcall(destination, action, map, key)
    if not ok or not valid then
        if pending == action then notify(ok and why or failure("检查目标格", valid)) end
        return
    end
    pending = nil
    if occupant then
        local called, message = pcall(moveIntoOccupiedSpace, action.item, map, space, occupant)
        notify(called and message or failure("移入仓位", message))
        return
    end
    local called, done, err = pcall(transfer, map, action.item,
        action.split and 1 or numberField(action.item, "Count"), numberValue(key, "目标格"), nil, space)
    if not called or not done then notify(failure("放置物品", called and err or done)) end
end

function mod:Run(kind, item, buttonSession)
    if bulk then notify("正在合并上次选中的物品。"); return end
    if buttonSession ~= nil and buttonSession ~= session then notify("物品按钮已过期，请重新点选。"); return end
    local stage = "读取选中物品"
    local ok, message = pcall(function()
        local map = CS.XiaWorld.World.Instance.map
        if kind == "merge" and (buttonSession ~= nil or item == nil) then
            local picker = CS.XiaWorld.UILogicMode_Select
            local selection = picker and picker.Instance and picker.Instance.SelectThings
            if selection and numberField(selection, "Count") > 1 then
                self:MergeSelected(self:SnapshotSelected(map, selection), map)
                return
            elseif buttonSession ~= nil and selection and (numberField(selection, "Count") ~= 1
                or numberField(selection[0], "ID") ~= item) then
                return "物品选择已变化，请重新点选目标堆。"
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
            if stackRoom(item) <= 0 then return "选中的目标堆已经满了。" end
            stage = "查找和合并同类物品"
            return merge(item, map)
        end
        local split = kind == "split"
        if not split and kind ~= "move" then return "未识别的物品操作。" end
        if split and (not stackable(item) or numberField(item, "Count") < 2 or not canDivide(item)) then
            return "请选择一堆至少两个可堆叠的物品。易腐物品可保留当前耐久，其他物品需要耐久完好。"
        end
        stage = "打开目标选格"
        local action = {item = item, map = map, origin = numberField(item, "Key"), split = split}
        pending = action
        world:EnterUILuaMode("TableCtrl", {
            KC = split and "Walkable|InLight" or "InLight",
            HeadMsg = split and "点空格放下拆出的物品" or "点仓位或空地，立即移动整堆",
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
    {"移动物品", "move", "点仓位安排弟子搬运整堆，点空地按原生规则放下。"},
    {"拆分一个", "split", "点空格，从这堆分出一个。"},
    {"合并同类", "merge", "合入所选堆直到堆满；普通成品饭食可跨菜品，按目标菜名与食用效果合并。"}
}

function mod:OnInit()
    pcall(loadDungDefinition)
end
function mod:OnRender()
    if not bulk then flushMergedLingOverlay() end
    if bulk then
        local job = bulk
        if job.map ~= CS.XiaWorld.World.Instance.map then bulk = nil; return end
        local ok, err = coroutine.resume(job.thread)
        if not ok or coroutine.status(job.thread) == "dead" then
            bulk = nil
            flushMergedLingOverlay()
            if not ok then
                notify("已确认合入 "..job.moved.." 个。"..failure("处理所选物品", err))
            else
                notify(err or "此次合并已结束。")
            end
        end
        return
    end
    local picker = CS.XiaWorld.UILogicMode_Select
    if picker and picker.Instance then observeSelection(CS.XiaWorld.World.Instance.map, picker.Instance.SelectThings) end
end

local function decorate(_, item)
    if not item or not item.IsValid then return end
    local picker = CS.XiaWorld.UILogicMode_Select
    if picker and picker.Instance then observeSelection(item.map, picker.Instance.SelectThings) end
    for _, b in ipairs(buttons) do
        removeAction(item, b[1])
        local cmd = string.format("GameMain:GetMod('TouchStackMove'):Run('%s',%d,%d)", b[2], numberField(item, "ID"), session)
        addAction(item, b[1], "res/Sprs/ui/icon_hand", cmd, b[3], nil)
    end
end

function mod:OnEnter()
    pcall(loadDungDefinition)
    GameMain:GetMod("_Event"):RegisterEvent(event, decorate, self)
end
function mod:OnLeave()
    lingOverlay = nil
    bulk, lastSingle = nil, nil
    session = session + 1
    pending = nil
    GameMain:GetMod("_Event"):UnRegisterEvent(event, self)
end
