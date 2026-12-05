local build = GameMain:GetMod("ACSMobileBuildCopy")
local commands = {
    {title = "建造", name = "ACSBuildCopy", order = 44, run = "Copy"},
    {title = "增加范围", name = "ACSStorageExpand", order = 45, run = "Expand"},
    {title = "缩减范围", name = "ACSStorageShrink", order = 46, run = "Shrink"}
}
local controls, host, shown = {}, nil, nil
local active, nextCheck, edit

local function number(value)
    if value ~= nil then return type(value) == "number" and value or Lib.ToNumber(value) end
end

local function homeMap()
    local x = CS.XiaWorld
    local current = x.World.Instance
    if current and not GameMain:IsLoading()
        and (current.GameMode == x.g_emGameMode.Normal or current.GameMode == x.g_emGameMode.HardCore) then
        return current.map
    end
end

local function ownedWarehouse(area, map)
    local x = CS.XiaWorld
    return map and area and area.map == map and area.def and area.def.Name == "Storage"
        and area.Camp == x.Fight.g_emFightCamp.Player
        and x.AreaMgr.Instance:FindAreaByID(number(area.ID)) == area
end

local function selected()
    local x = CS.XiaWorld
    local map = homeMap()
    local logic = x.UILogicMgr.Instance
    local mode = x.UILogicMode_Select.Instance
    if not map or not logic or not mode or logic:GetCurMode() ~= mode then return end
    local list = mode.SelectThings
    if list and number(list.Count) > 1 then return end
    local thing = mode.CurSelectThing
    if thing and thing.IsValid and thing.AtG and thing.map == map and thing.def
        and thing.def.Name == "Wall" and thing.ThingType == x.g_emThingType.Building
        and thing.Camp == x.Fight.g_emFightCamp.Player and thing.StuffDef then
        return thing, map, "wall"
    end
    local area = mode.CurSelectArea
    if ownedWarehouse(area, map) then return area, map, "storage" end
    if thing and thing.IsValid and thing.map == map then
        local space = thing.ThingType == x.g_emThingType.Space and thing or thing.SpaceThing
        if space and ownedWarehouse(space.ParentArea, map) then return space.ParentArea, map, "storage" end
    end
end

local function menuEntry(logic, category, kind, name)
    local found, categories = logic.MainMenuListDatas:TryGetValue("Builds")
    if not found or not categories then return end
    local present, entries = categories:TryGetValue(category)
    if not present or not entries then return end
    for i = 0, number(entries.Count) - 1 do
        local entry = entries[i]
        if entry and entry.CMDType == kind and entry.ObjName == name then return entry end
    end
end

local function openBuild(mode, entry, ...)
    local x = CS.XiaWorld
    local logic = x.UILogicMgr.Instance
    local game = CS.Wnd_GameMain.Instance
    -- The stock toolbar opens the build list before entering its selected
    -- tool. ChangeMode receives exactly the arguments used by that toolbar.
    local ok, errorMessage = pcall(function(...)
        game:OpenBuild()
        logic:ChangeMode(mode, entry, false, ...)
    end, ...)
    if not ok then
        print("[ACSMobileBuildCopy] " .. tostring(errorMessage))
        if logic.Mode == mode then pcall(logic.ChangeMode, logic, x.g_emUILogicMode.Select, nil, false) end
        world:ShowMsgBox("当前游戏版本未能打开这个建造工具，请从原生建造菜单选取。", "建造")
    end
end

local function storageTool(area)
    local x = CS.XiaWorld
    local entry = menuEntry(x.UILogicMgr.Instance, "区域", "Area", "AreaStorage")
    if not entry then
        world:ShowMsgBox("没有找到原生仓库建造项。", "建造")
        return
    end
    local tool = x.g_emUICommandType.AreaStorage
    if area then
        -- UILogicMode_Area uses the optional origin ID to add the drag
        -- rectangle to the existing area instead of creating a new one.
        openBuild(x.g_emUILogicMode.Area, entry, tool, CS.XLua.Cast.Int32(number(area.ID)))
    else
        openBuild(x.g_emUILogicMode.Area, entry, tool)
    end
end

function build:Copy(target, _, kind)
    if kind == "storage" then storageTool();return end
    local x = CS.XiaWorld
    local entry = menuEntry(x.UILogicMgr.Instance, "结构", "Build", target.def.Name)
    if entry then openBuild(x.g_emUILogicMode.Build, entry, target.def.Name, target.StuffDef)
    else world:ShowMsgBox("没有找到这面墙的原生建造项。", "建造") end
end

function build:Expand(area)
    storageTool(area)
end

local function editing(request)
    return active and request == edit and homeMap() == request.map and ownedWarehouse(request.area, request.map)
end

local function canRemove(area, map, key)
    local kinds = CS.XiaWorld.g_emThingType
    local space = map.Things:GetThingAtGrid(key, kinds.Space)
    return space and space.ParentArea == area and not space.CurThing and space.Lock
        and number(space.Lock.LockCount) == 0 and not space.LockThingDef
        and not map.Things:GetThingAtGrid(key, kinds.Item)
        and not map.Things:GetThingAtGrid(key, kinds.Building)
end

local function shrinkPreview(r, last)
    local map, area = r.map, r.area
    local size = number(map.Size)
    local x1, y1, x2, y2 = r.first % size, math.floor(r.first / size), last % size, math.floor(last / size)
    local left, right = math.min(x1, x2), math.max(x1, x2)
    local bottom, top = math.min(y1, y2), math.max(y1, y2)
    local grids = area.m_lisGrids
    local keys, skipped = {}, 0
    for i = 0, number(grids.Count) - 1 do
        local key = number(grids[i])
        local x, y = key % size, math.floor(key / size)
        if x >= left and x <= right and y >= bottom and y <= top then
            if canRemove(area, map, key) then keys[#keys + 1] = key
            else skipped = skipped + 1 end
        end
    end
    if #keys == number(grids.Count) then table.remove(keys);skipped = skipped + 1 end
    if #keys == 0 then
        edit = nil
        world:ShowMsgBox("圈选范围内没有可移除的空仓位。", "缩减范围")
        return
    end
    local label = string.format("从当前仓库移除 %d 个空仓位", #keys)
    if skipped > 0 then label = label .. string.format("，保留 %d 格", skipped) end
    world:ShowSelectBox(label, {"确认缩减", "取消"}, 1, 1, function(choice)
        if not editing(r) then return end
        edit = nil
        if not choice or number(choice.Count) ~= 1 or number(choice[0]) ~= 0 then return end
        local removed = 0
        for _, key in ipairs(keys) do
            if number(area.m_lisGrids.Count) > 1 and canRemove(area, map, key) then
                local ok = pcall(area.RemoveGrid, area, key)
                if ok and not area:GridInArea(key) then removed = removed + 1 end
            end
        end
        world:ShowMsgBox(string.format("已移除 %d 格，保留有物品、已预订或已改变的仓位。", removed), "缩减范围")
    end)
end

local function pickCorner(r)
    local request = {Self = build, KC = "InLight", HeadMsg = r.first
        and "点对角圈选要移除的空仓位，点返回取消" or "点要缩减范围的第一个角，点返回取消"}
    r.request = request
    function request.Check(_, map, key)
        key = number(key)
        return editing(r) and r.request == request and map == r.map and key ~= nil and map:KeyVaild(key)
    end
    function request.Apply(_, map, key, mode)
        if r.pending or not mode or mode.tbInfo ~= request or not request.Check(nil, map, key) then return end
        key = number(key)
        r.mode = mode
        r.pending = function()
            if r.first then shrinkPreview(r, key)
            else r.first = key;pickCorner(r) end
        end
    end
    world:EnterUILuaMode("TableCtrl", request)
end

function build:Shrink(area, map)
    local logic = GameMain:GetMod("_LogicMode", true)
    if logic and logic.pLogicMode then return end
    local request = {area = area, map = map}
    edit = request
    pickCorner(request)
end

local function updateEdit()
    local r = edit
    if not r then return end
    if not editing(r) then edit = nil;return end
    if not r.pending then return end
    if r.mode then
        if r.mode.tbInfo and r.mode.tbInfo ~= r.request then edit = nil;return end
        if r.mode:GetLogicMode() then return end
    end
    local nextStep = r.pending
    r.pending, r.mode = nil, nil
    nextStep()
end

local function clear()
    for _, button in pairs(controls) do
        if not button.isDisposed then button:Dispose() end
    end
    controls, host, shown = {}, nil, nil
end

local function makeButton(ui, action)
    local button = UIPackage.CreateObject("InGame", "WndBnt3_Freesize").asButton
    button.name, button.title = action.name, action.title
    ui:AddChild(button)
    button.onClick:Add(function(ctx)
        if ctx then ctx:StopPropagation() end
        if not active or controls[action.name] ~= button or button.isDisposed or not button.visible then return end
        local target, map, kind = selected()
        if target and target == shown and (action.run == "Copy" or kind == "storage") then
            local ok, why = pcall(build[action.run], build, target, map, kind)
            if not ok then
                print("[ACSMobileBuildCopy] " .. tostring(why))
                world:ShowMsgBox("当前无法打开此操作，请重新选中建筑或仓库。", action.title)
            end
        end
    end)
    return button
end

local function update()
    updateEdit()
    local game = CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local ui = game and game.UIInfo
    if ui ~= host then clear();host = ui end
    local target, _, kind = selected()
    shown = target
    if not ui or ui.isDisposed then return end
    for _, action in ipairs(commands) do
        local visible = target ~= nil and (action.run == "Copy" or kind == "storage")
        local button = controls[action.name]
        if visible and (not button or button.isDisposed) then
            button = makeButton(ui, action)
            controls[action.name] = button
        end
        if button and not button.isDisposed then
            button.visible = visible
            if visible then GameMain.ACSRightButton(ui, button, action.order) end
        end
    end
end

function build:OnEnter()
    active, nextCheck = true, nil
end

function build:OnRender()
    if not active then return end
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if type(now) == "number" then
        if not (edit and edit.pending) and nextCheck and now < nextCheck and now >= nextCheck - 0.2 then return end
        nextCheck = now + 0.2
    end
    local ok, why = pcall(update)
    if not ok and self.lastError ~= tostring(why) then
        self.lastError = tostring(why)
        print("[ACSMobileBuildCopy] " .. self.lastError)
    end
end

function build:OnLoad()
    edit = nil
    clear()
end

function build:OnLeave()
    active = false
    self:OnLoad()
end
