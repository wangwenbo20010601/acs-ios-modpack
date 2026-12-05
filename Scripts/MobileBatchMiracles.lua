local mod = GameMain:GetMod("ACSMobileBatchMiracles")
local title = "批量神通"
local orders, elapsed = {}, 0
local button, host, active, nextCheck
local shownMap, shownTargets
local supported = {
    "SeachSoul", "SoulCrystalYouPowerUp", "JieHuiDaoPowerUp", "AbsorbGong_5", "AbsorbGong_6",
    "Prophesy_MapStory", "FengshuiItemOpen",
    "PlantGrowUp", "PlantGrowUp_Gong1", "PlantGrowUp_Gong9", "AbsorbLing_Item", "MakeSoulCrystal",
    "AbsorbLing_Body", "AbsorbGong_1", "AbsorbGong_1_Gong9", "AbsorbGong_2", "AbsorbGong_2_Gong7",
    "AbsorbGong_3", "AbsorbGong_3_Gong11", "AbsorbGong_7", "Healing_Damage", "BuildBody",
}
local reagents = {SoulCrystalYouPowerUp = "Item_SoulCrystalYou", JieHuiDaoPowerUp = "Item_God_JieHui"}
local known = {}
for _, spell in ipairs(supported) do known[spell] = true end

local function number(value)
    if value ~= nil then return type(value) == "number" and value or Lib.ToNumber(value) end
end

local function mapNow()
    local w = CS.XiaWorld.World.Instance
    return w and w.map
end

local function onMap(thing, map)
    return thing and thing.IsValid and thing.AtG and thing.map == map
end

local function find(id)
    return CS.XiaWorld.ThingMgr.Instance:FindThingByID(id)
end

local function notify(text)
    world:ShowMsgBox(text, title)
end

local function log(why)
    print("[ACSMobileBatchMiracles] " .. tostring(why))
end

local function practice(actor)
    return actor.PropertyMgr and actor.PropertyMgr.Practice
end

local function caster(actor, map)
    return onMap(actor, map) and actor.ThingType == g_emThingType.Npc
        and actor.IsPlayerThing and actor.IsAlive and not actor.IsDeath and not actor.IsCorpse
        and not actor.IsPuppet and not actor.IsRent and actor.IsMagicRank
end

local function definition(actor, id)
    if not known[id] then return end
    local p = practice(actor)
    if p and p.Magics and p.Magics:Contains(id) then
        local data = CS.XiaWorld.PracticeMgr.Instance:GetMagicDef(id)
        if data and data.Name == id then return data end
    end
end

local function command(def)
    return def.CMD and def.CMD ~= "" and def.CMD or "MagicNormal"
end

local function buttonFor(actor, spell)
    -- Use the same actor-specific enable check as the stock spell button.
    -- It accounts for lifespan, Qi, cultivation, materials and extra costs.
    local stock = CS.NpcMagicBnt
    assert(stock and type(stock.GetBntData) == "function", "没有可用的原生神通按钮")
    local data = stock.GetBntData(spell, actor)
    assert(data and data.IsEnable, "没有可用的原生神通消耗检查")
    return data
end

local function modeFor(actor, def, map)
    local engine = CS.XiaWorld
    local mode
    -- Initialise a private copy of the native target selector. Entering
    -- the live picker here would pause play and clear the map selection.
    if command(def) == "MagicNormal" then
        mode = engine.UILogicMode_MagicCommand()
        mode.magicname, mode.magic, mode.bind = def.Name, def, actor
        mode.MagicClass = engine.PracticeMgr.Instance:GetMagicClass(def.Name)
        mode.autoleave = false
    else
        mode = engine.UILogicMode_IndividualCommand()
        mode.BindThing, mode.Type, mode.szParam = actor, def.SelectType, def.CMD
        mode.flag, mode.magicname = def.CheckFlag, def.Name
    end
    mode.map = map
    assert(type(mode.ToCheckThing) == "function" and type(mode.Apply2Thing) == "function",
        "没有可用的原生神通选取接口")
    return mode
end

local function targetAt(thing, map)
    return onMap(thing, map) and not thing.Hide and not thing.InDark
        and (thing.ThingType == g_emThingType.Npc or thing.ThingType == g_emThingType.Item
            or thing.ThingType == g_emThingType.Plant)
end

local function checkTarget(mode, def, target, map)
    if not targetAt(target, map) then return false end
    if command(def) == "MagicNormal" then return mode:ToCheckThing(target) end
    return mode:ToCheckThing(number(target.Key), target)
end

local function runTarget(mode, target)
    local logic = CS.XiaWorld.UILogicMgr.Instance
    local last = logic.CommandThing
    local ok, why = pcall(mode.Apply2Thing, mode, number(target.Key), target)
    logic.CommandThing = last
    if not ok then error(why) end
end

local function quench(actor, mode, def, target, map)
    -- Queue one native quench. The stock command's AddCostItem reserves
    -- exact units now and handles both single and multiple reagent stacks.
    local needed = number(mode.cuiCostCount)
    assert(needed and needed >= 1, "无法读取原生淬炼消耗")
    local items = map.Things:FindItems(nil, 9999, 999, reagents[def.Name], 0, nil, 0, 9999, nil, false, false)
    local free, first = 0, nil
    for i = 0, items and (number(items.Count) or 0) - 1 or -1 do
        local item = items[i]
        local available = number(item.FreeCount) or 0
        free = free + available
        if available > 0 and not first then first = item end
    end
    if free < needed then return false end
    local cmd = actor:AddCommand(def.CMD, target)
    if not cmd then return false end
    local ok, why = pcall(function()
        local exposed, attach = pcall(function() return cmd.AddCostItem end)
        if exposed and type(attach) == "function" then
            attach(cmd, items, needed)
        else
            local cast = CS.XLua and CS.XLua.Cast and CS.XLua.Cast.Int32
            assert(needed == 1 and cast and first.Lock, "无法按原生数量保留淬炼材料")
            -- Native AddCostItem uses this same representation for one unit.
            cmd.WorkParam2 = cast(number(first.ID))
            first.Lock:Lock(cmd, 1)
        end
        cmd.WorkParam3 = def.Name
    end)
    if not ok then
        -- Finishing the native command also releases any partial reservation.
        if actor:CheckCommandSingle(def.CMD, false) == cmd then actor:RemoveCommand(def.CMD, false) end
        error(why)
    end
    return true
end

local function selected()
    local engine = CS.XiaWorld
    local map, selection = mapNow(), engine.UILogicMode_Select.Instance
    if not map or not selection or GameMain:IsLoading()
        or engine.UILogicMgr.Instance:GetCurMode() ~= selection then return end
    local list = selection.SelectThings
    local ids, seen = {}, {}
    local function add(item)
        local id = item and number(item.ID)
        if id and not seen[id] and targetAt(item, map) then
            ids[#ids + 1], seen[id] = id, true
        end
    end
    for i = 0, list and (number(list.Count) or 0) - 1 or -1 do
        add(list[i])
    end
    if #ids == 0 then add(selection.CurSelectThing) end
    return map, ids
end

local function stillSelected(map, ids)
    local current, currentIds = selected()
    if current ~= map or #currentIds ~= #ids then return false end
    for index, id in ipairs(ids) do
        if currentIds[index] ~= id then return false end
    end
    return true
end

function mod:Queue(map, actor, spell, targets)
    if map ~= mapNow() or not caster(actor, map) then return 0 end
    local def = definition(actor, spell)
    if not def then return 0 end
    local id = number(actor.ID)
    local queue = orders[id]
    if queue then return 0 end
    local checked, seen = {}, {}
    if spell == "Prophesy_MapStory" then
        checked[1] = id
    else
        local mode = modeFor(actor, def, map)
        for _, key in ipairs(targets) do
            if not seen[key] and checkTarget(mode, def, find(key), map) then
                checked[#checked + 1], seen[key] = key, true
            end
        end
    end
    if #checked > 0 then orders[id] = {spell = spell, targets = checked, next = 1} end
    return #checked
end

local function advance(map, id, order)
    local actor = find(id)
    if not caster(actor, map) then return false end
    local def = definition(actor, order.spell)
    if not def then return false end
    local cmd = command(def)
    if actor:CheckCommandSingle(cmd, false) then return true end
    if order.next > #order.targets then return false end
    if not actor:CanDoMagic() then return true end
    local stock = buttonFor(actor, def.Name)
    if not stock.IsEnable(actor, nil) then
        notify(actor:GetName() .. "当前无法支付「" .. def.DisplayName .. "」的消耗，已取消剩余目标。")
        return false
    end
    if def.Name == "Prophesy_MapStory" then
        stock.Act(actor, nil)
        order.next = order.next + 1
    else
        local mode = modeFor(actor, def, map)
        while order.next <= #order.targets do
            local target = find(order.targets[order.next])
            order.next = order.next + 1
            if checkTarget(mode, def, target, map) then
                if reagents[def.Name] then
                    if not quench(actor, mode, def, target, map) then
                        notify("可用淬炼材料不足，或原生淬炼指令未能安排。")
                        return false
                    end
                else
                    runTarget(mode, target)
                end
                if not actor:CheckCommandSingle(cmd, false) then
                    notify("游戏未接受「" .. def.DisplayName .. "」指令，已取消剩余目标。")
                    return false
                end
                return true
            end
        end
    end
    return false
end

function mod:OnStep(dt)
    if not next(orders) or GameMain:IsLoading() then return end
    elapsed = elapsed + (dt or 0)
    if elapsed < 0.6 then return end
    elapsed = 0
    local map = mapNow()
    if not map then return end
    for id, order in pairs(orders) do
        local ok, keep = pcall(advance, map, id, order)
        if not ok or not keep then orders[id] = nil end
        if not ok then
            log(keep)
            notify("当前版本无法提交原生神通，已取消这组神通。")
        end
    end
end

local function spellRows(actor, map, targets)
    local rows, failed = {}, false
    for _, spell in ipairs(supported) do
        local def = definition(actor, spell)
        if def then
            local ok, count = pcall(function()
                if spell == "Prophesy_MapStory" then
                    return #targets == 1 and targets[1] == number(actor.ID) and 1 or 0
                end
                local mode = modeFor(actor, def, map)
                local validCount = 0
                for _, id in ipairs(targets) do
                    if checkTarget(mode, def, find(id), map) then validCount = validCount + 1 end
                end
                return validCount
            end)
            if not ok then
                if not failed then log(count) end
                failed = true
            elseif count > 0 then
                rows[#rows + 1] = {id = spell, label = def.DisplayName .. " · " .. count .. " 个目标"}
            end
        end
    end
    return rows, failed
end

function mod:Open()
    local map, targets = selected()
    if not map or #targets == 0 then notify("请先在地图上选中神通目标。"); return end
    local scroll = GameMain:GetMod("ACSMobileScrollMenu")
    local function valid() return stillSelected(map, targets) end
    local function show(page)
        page.active, page.searchable = valid, true
        local ok, why = scroll:Show(self, page)
        if not ok then error(why) end
    end

    local list = map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    local people = {}
    for i = 0, number(list.Count) - 1 do
        local actor = list[i]
        if caster(actor, map) then
            local id = number(actor.ID)
            if not orders[id] then
                local p = practice(actor)
                if p and p.Magics then
                    for _, spell in ipairs(supported) do
                        if p.Magics:Contains(spell) then
                            people[#people + 1] = {id = id, label = actor:GetName()}
                            break
                        end
                    end
                end
            end
        end
    end
    if #people == 0 then notify("当前没有空闲且学会相应神通的弟子。"); return end

    local function chooseCaster()
        show({title = "批量神通 · 选择施法弟子", rows = people, choose = function(person)
            local actor = find(person.id)
            if not caster(actor, map) then return end
            local ok, rows, failed = pcall(spellRows, actor, map, targets)
            if not ok then log(rows);notify("当前版本无法载入原生神通选取接口。");return end
            if #rows == 0 then
                notify(failed and "当前版本无法载入部分原生神通，已选目标没有可批量施放的神通。"
                    or "此弟子没有适用于已选目标的神通。")
                return
            end
            show({title = actor:GetName() .. " · 选择神通", rows = rows, back = chooseCaster,
                choose = function(row)
                    scroll:Close(self)
                    local queued, result = pcall(mod.Queue, self, map, actor, row.id, targets)
                    if not queued then log(result);notify("当前版本无法安排这项神通。")
                    elseif result > 0 then notify("已安排 " .. result .. " 次，弟子会依次施法。")
                    else notify("目标已变更，或该弟子已有批量神通。") end
                end})
        end})
    end
    chooseCaster()
end

local function releaseButton()
    if button and not button.isDisposed then button:Dispose() end
    button, host = nil, nil
    shownMap, shownTargets = nil, nil
end

function mod:OnRender()
    if not active then return end
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if nextCheck and now >= nextCheck - 0.2 and now < nextCheck then return end
    nextCheck = now + 0.2
    local ok, why = pcall(function()
        local game = CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
        local ui = game and game.UIInfo
        if ui ~= host then releaseButton();host = ui end
        if not ui or ui.isDisposed then return end
        local map, ids = selected()
        shownMap, shownTargets = map, ids
        local visible = ids and #ids > 0
        if visible and (not button or button.isDisposed) then
            local b = UIPackage.CreateObject("InGame", "WndBnt3_Freesize").asButton
            ui:AddChild(b)
            b.name, b.title = "ACSBatchMiraclesAction", title
            b.onClick:Add(function()
                if not active or b ~= button or b.isDisposed or not b.visible
                    or not shownMap or not stillSelected(shownMap, shownTargets) then return end
                local opened, err = pcall(mod.Open, mod)
                if not opened then log(err);notify("当前无法打开批量神通。") end
            end)
            button = b
        end
        if button and not button.isDisposed then
            button.visible = visible == true
            if visible then GameMain.ACSRightButton(ui, button, 55) end
        end
    end)
    if not ok then
        if button and not button.isDisposed then button.visible = false end
        if self.lastError ~= tostring(why) then
            self.lastError = tostring(why)
            log(why)
        end
    end
end

function mod:OnSave()
    local rows = {}
    for id, order in pairs(orders) do rows[#rows + 1] = {id = id, order = order} end
    return rows
end

function mod:OnLoad(rows)
    orders, elapsed = {}, 0
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local order = row.order
        if type(row.id) == "number" and type(order) == "table" and known[order.spell]
            and type(order.targets) == "table" and type(order.next) == "number"
            and order.next >= 1 and order.next <= #order.targets + 1 then
            orders[row.id] = order
        end
    end
end

function mod:OnEnter()
    local engine = CS.XiaWorld
    if xlua and xlua.private_accessible then
        for _, class in ipairs({engine.UILogicMode_MagicCommand, engine.UILogicMode_IndividualCommand,
            engine.UILogicMode_SelectThingsBase}) do
            pcall(xlua.private_accessible, class)
        end
    end
    active, nextCheck = true, nil
    local shortcuts = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if shortcuts and shortcuts.register then
        shortcuts:register("批量操作", "取消后续批量神通", function()
            orders = {}
            notify("已取消后续批量神通，已交给游戏的指令会继续执行。")
        end)
    end
end

function mod:OnLeave()
    active = false
    releaseButton()
    local scroll = GameMain:GetMod("ACSMobileScrollMenu", true)
    if scroll then scroll:Close(self) end
    self:OnLoad(nil)
end
