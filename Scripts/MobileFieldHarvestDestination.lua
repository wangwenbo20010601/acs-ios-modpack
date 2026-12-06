local destination = GameMain:GetMod("ACSFieldHarvestDestination")
local title = "收获去向"
local configured, pending, revision

local function integer(value)
    if type(value) == "table" or type(value) == "userdata" then
        local ok, n = pcall(Lib.ToNumber, value)
        value = ok and n
    end
    value = tonumber(value)
    if value and value > 0 and value <= 2147483647 and value % 1 == 0 then return value end
end

local function homeMap()
    local engine = CS.XiaWorld
    local w = engine.World.Instance
    local modes = engine.g_emGameMode
    if w and not GameMain:IsLoading() and (w.GameMode == modes.Normal or w.GameMode == modes.HardCore) then
        return w.map
    end
end

local function validStorage(area, map)
    local cells = area and area.m_lisGrids
    return cells and integer(cells.Count) and area.map == map and area.def and area.def.Name == "Storage"
end

local function visibleCell(map, key)
    return map and key and map:KeyVaild(key) and not map:IsInDark(key, true)
end

local function canDropAt(map, key, requireEmpty)
    if not visibleCell(map, key) or not map:CheckGridWalkAble(key, false) then return false end
    local types, things = CS.XiaWorld.g_emThingType, map.Things
    if things:GetThingAtGrid(key, types.Building) or things:GetThingAtGrid(key, types.Plant) then return false end
    local item = things:GetThingAtGrid(key, types.Item)
    if item then return not requireEmpty end
    return map:GirdCanDrop(key, 1, nil, false, nil)
end

local function selectCell(map, key)
    if not visibleCell(map, key) then return nil, "请点地图上可见的仓库或空地。" end
    local mgr = CS.XiaWorld.AreaMgr.Instance
    local area = mgr:CheckArea(key, "Storage")
    if validStorage(area, map) then
        return {kind = "storage", key = key, areaId = integer(area.ID)}
    end
    if canDropAt(map, key, true) then
        return {kind = "ground", key = key}
    end
    return nil, "请点仓库，或选一格可通行、可放物品的空地。"
end

local function copy(spec)
    if spec then return {kind = spec.kind, key = spec.key, areaId = spec.areaId} end
end

function destination:Get(map)
    if map and map == homeMap() then return copy(configured) end
end

function destination:Resolve(map, spec)
    if not map or map ~= homeMap() or not spec then return end
    if spec.kind == "storage" then
        local mgr = CS.XiaWorld.AreaMgr.Instance
        local area
        if spec.areaId then
            area = mgr:FindAreaByID(spec.areaId)
        else
            area = mgr:CheckArea(spec.key, "Storage")
        end
        if validStorage(area, map) then return area end
        return nil, "已选仓库不可用，请重新设置收获去向。"
    end
    if spec.kind == "ground" and canDropAt(map, spec.key, false) then return spec.key end
    return nil, "已选地格不可用，请重新设置收获去向。"
end

local function caption(map, spec)
    if not spec then return "就近落地" end
    local target = destination:Resolve(map, spec)
    if not target then return spec.kind == "storage" and "已选仓库不可用" or "已选地格不可用" end
    if spec.kind == "storage" then
        return target.Name and target.Name ~= "" and ("仓库「" .. target.Name .. "」") or "指定仓库"
    end
    local point = GridMgr:Key2P(target)
    return "指定空地（" .. Lib.ToNumber(point[0]) .. "，" .. Lib.ToNumber(point[1]) .. "）"
end

local function owns(task)
    return task.native and task.logic.pLogicMode == task.native and task.mode.tbInfo == task.request
end

local function cancelPending()
    local task = pending
    pending = nil
    if task and owns(task) then
        pcall(function()
            local engine = CS.XiaWorld
            engine.UILogicMgr.Instance:ChangeMode(engine.g_emUILogicMode.Select, nil, false)
        end)
    end
end

local function begin(task)
    local logic = GameMain:GetMod("_LogicMode", true)
    local mode = logic and logic:GetMode("TableCtrl")
    if not mode or logic.pLogicMode then return false end
    task.logic, task.mode = logic, mode
    local function check(map, k)
        if pending ~= task or not owns(task) or task.pick or map ~= task.map or map ~= homeMap() then return end
        return selectCell(map, integer(k))
    end
    task.request = {Self = task, KC = "InLight", HeadMsg = "点仓库或可通行空地设置收获去向，点返回取消。",
        Check = function(_, map, k)
            local spec, why = check(map, k)
            return spec ~= nil, why
        end,
        Apply = function(_, map, k) task.pick = check(map, k) or task.pick end}
    local ok, why = pcall(world.EnterUILuaMode, world, "TableCtrl", task.request)
    task.native = logic.pLogicMode
    if not ok then print("[ACSFieldHarvestDestination] " .. tostring(why)) end
    return ok and owns(task)
end

local function invalidate()
    revision = (revision or 0) + 1
    cancelPending()
end

function destination:Open()
    local map = homeMap()
    if not map then return end
    invalidate()
    local generation = revision
    local actions = {"在地图上指定仓库或空地"}
    if configured then actions[#actions + 1] = "恢复就近落地" end
    world:ShowSelectBox(title .. " · " .. caption(map, configured), actions, 1, 1, function(rows)
        if revision ~= generation or homeMap() ~= map or not rows or integer(rows.Count) ~= 1 then return end
        local index = tonumber(Lib.ToNumber(rows[0]))
        invalidate()
        if index == 0 then
            pending = {map = map}
        elseif index == 1 and configured then
            configured = nil
            world:ShowMsgBox("一键收获已恢复就近落地。", title)
        end
    end)
end

function destination:OnRender()
    local task = pending
    if not task then return end
    if task.map ~= homeMap() then cancelPending(); return end
    if not task.native then
        local root = CS.FairyGUI.GRoot.inst
        if root.hasModalWindow or root.hasAnyPopup then return end
        if not begin(task) then
            cancelPending()
            world:ShowMsgBox("请先结束当前地图操作，再设置收获去向。", title)
        end
        return
    end
    if owns(task) then return end
    pending = nil
    -- TableCtrl may keep its Lua request after the native picker closes.
    if task.logic.pLogicMode or not task.pick then return end
    local target, why = self:Resolve(task.map, task.pick)
    if not target then world:ShowMsgBox(why, title); return end
    configured = task.pick
    world:ShowMsgBox("一键收获将送往" .. caption(task.map, configured) .. "。", title)
end

function destination:OnSave()
    return {destination = copy(configured)}
end

function destination:OnLoad(data)
    invalidate()
    configured = nil
    local spec = type(data) == "table" and data.destination
    if type(spec) ~= "table" then return end
    local key = integer(spec.key)
    if key and (spec.kind == "storage" or spec.kind == "ground") then
        configured = {kind = spec.kind, key = key, areaId = spec.kind == "storage" and integer(spec.areaId) or nil}
    end
end

function destination:OnLeave() self:OnLoad(nil) end
function destination:NeedSyncData() return true end
function destination:OnSyncSave() return self:OnSave() end
function destination:OnSyncLoad(data) self:OnLoad(data) end
