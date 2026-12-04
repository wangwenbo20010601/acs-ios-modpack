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
        and item.Actable and not item.IsEnemyThing and not item.IsInRemote and not item.LockSelf
        and (item.Author == nil or item.Author == "") and number(item.FreeCount) > 0
        and number(item.InWhoseBag) <= 0 and number(item.InWhoseHand) <= 0 and number(item.EquipByWho) <= 0
        and number(item.Rate) <= rank and number(item.Fabao:GetProperty(attackPower)) <= power
        and not item:CheckCommandSingle("Carry", false) and not item:CheckCommandSingle("PutCarry", false)
end

local function queue(array)
    local map = currentMap()
    if not isArray(array, map) then return "请先选中本门已完工的护山剑阵。" end
    -- The native request can clear existing material orders on unfinished buildings.
    if array.WaittingItem and array.WaittingItem ~= "" then return "剑阵还有材料待配送，请完工后再试。" end
    local rank, power = limits()
    local attackPower = CS.XiaWorld.Fight.g_emFaBaoP.AttackPower
    local items = map.Things:FindItems(nil, 9999, 9999, "FightFaBao", 0, nil, 0, 9999, nil, false, false)
    local queued, failed = 0, 0
    if items then
        for i = 0, number(items.Count) - 1 do
            local item = items[i]
            if qualifies(item, map, rank, power, attackPower) then
                local ok = pcall(function() array.Bag:AddBegItem(item, 1, "Carry") end)
                if ok then queued = queued + 1 else failed = failed + 1 end
            end
        end
    end
    if queued == 0 and failed == 0 then
        return ("没有可归阵的地面法宝。当前筛选为品阶不高于 %g、威力不高于 %g。"):format(rank, power)
    end
    local message = ("已安排弟子搬运 %d 件法宝到所选剑阵。"):format(queued)
    if failed > 0 then message = message..("有 %d 件未能安排，请查看剑阵的待搬运任务。"):format(failed) end
    return message
end

function mod:Run(array)
    local ok, message = pcall(queue, array)
    world:ShowMsgBox(ok and message or "未能完成归阵安排，请检查剑阵的待搬运任务。", title)
end

local function selectArray(_, thing)
    if isArray(thing, currentMap()) then
        GameMain.ACSAddAction(thing, title, "res/Sprs/ui/icon_luru01",
            "GameMain:GetMod('ACSMobileSwordArray'):Run(bind)",
            "按极乐设置的品阶和威力安排搬运闲置法宝。法宝入阵后无法取出。")
    end
end

function mod:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectBuilding, selectArray, self)
end

function mod:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectBuilding, self)
end
