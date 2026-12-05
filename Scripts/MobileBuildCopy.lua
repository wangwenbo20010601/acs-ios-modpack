local build = GameMain:GetMod("ACSMobileBuildCopy")
local areas = {
    Storage = {name = "AreaStorage", title = "新建同类仓库"},
    Plant = {name = "AreaPlant", title = "新建同类农田"},
    DisciplePlant = {name = "DiscipleAreaPlant", title = "新建同类药田"}
}
local active, nextCheck, button, host, shown, entry

local function number(value)
    if value ~= nil then return type(value) == "number" and value or Lib.ToNumber(value) end
end

local function selected()
    local x = CS.XiaWorld
    local current = x.World.Instance
    local logic = x.UILogicMgr.Instance
    local mode = x.UILogicMode_Select.Instance
    if not current or GameMain:IsLoading() or not logic or not mode or logic:GetCurMode() ~= mode
        or (current.GameMode ~= x.g_emGameMode.Normal and current.GameMode ~= x.g_emGameMode.HardCore) then return end
    local map = current.map
    local list = mode.SelectThings
    if not map or (list and number(list.Count) > 1) then return end

    local thing = mode.CurSelectThing
    local localThing = thing and thing.IsValid and thing.AtG and thing.map == map
    if localThing and thing.ThingType == x.g_emThingType.Building then
        if thing.def and thing.def.Building and (number(thing.def.Disable) or 0) <= 0 then return thing end
        return
    end

    local area = mode.CurSelectArea
    if not area and localThing then
        local types = x.g_emThingType
        if thing.ThingType == types.Space then
            area = thing.ParentArea
        elseif thing.ThingType == types.Plant and thing.SpaceThing then
            area = thing.SpaceThing.ParentArea
        end
    end
    local areaTool = area and area.def and areas[area.def.Name]
    if areaTool and area.map == map and area.Camp == x.Fight.g_emFightCamp.Player
        and x.AreaMgr.Instance:FindAreaByID(number(area.ID)) == area then
        return area, areaTool
    end
end

local function menuEntry(categories, kind, name)
    local variant
    local groups = categories:GetEnumerator()
    while groups:MoveNext() do
        local entries = groups.Current.Value
        for i = 0, number(entries.Count) - 1 do
            local candidate = entries[i]
            if candidate and candidate.CMDType == kind then
                if candidate.ObjName == name then return candidate end
                if kind == "Build" and (candidate.Name == name or candidate.ExName == name
                    or candidate.DataName == name) then variant = candidate end
            end
        end
    end
    return variant
end

local function lookup(target, areaTool)
    local menus = CS.XiaWorld.UILogicMgr.Instance.MainMenuListDatas
    local found, categories = menus:TryGetValue("Builds")
    if not found or not categories then return end
    return menuEntry(categories, areaTool and "Area" or "Build", areaTool and areaTool.name or target.def.Name)
end

local function available(tool, target, areaTool)
    if not tool or number(tool.BuildMode) == 1 then return false end
    local school = CS.XiaWorld.SchoolMgr.Instance
    local game = CS.GameMain and CS.GameMain.Instance
    if game and game.QuickBuild then return true end
    if (number(tool.Unlock) or 0) > number(school.UnLockLevel) then return false end
    return areaTool or (number(target.def.Building.AutoUnLock) or 0) > 0
        or school:IsBuildingInUnLockList(target.def.Name)
end

local function openBuild(target, areaTool, tool)
    local x = CS.XiaWorld
    local logic = x.UILogicMgr.Instance
    local game = CS.Wnd_GameMain.Instance
    game:OpenBuild()
    -- Enter the native preview only. The player's next map gesture still
    -- chooses the position or area, and the existing building is never moved.
    if areaTool then
        logic:ChangeMode(x.g_emUILogicMode.Area, tool, false, x.g_emUICommandType[areaTool.name])
    else
        logic:ChangeMode(x.g_emUILogicMode.Build, tool, false, target.def.Name, target.StuffDef)
    end
end

local function clear()
    if button and not button.isDisposed then button:Dispose() end
    button, host, shown, entry = nil, nil, nil, nil
end

local function attach(ui)
    local b = UIPackage.CreateObject("InGame", "WndBnt3_Freesize").asButton
    b.name = "ACSBuildCopy"
    ui:AddChild(b)
    b.onClick:Add(function(ctx)
        if ctx then ctx:StopPropagation() end
        if not active or b ~= button or b.isDisposed or not b.visible then return end
        local ok, reason = pcall(function()
            local target, areaTool = selected()
            local game = CS.Wnd_GameMain.Instance
            if not target or target ~= shown or not game or game.UIInfo ~= ui then return end
            local tool = lookup(target, areaTool)
            if available(tool, target, areaTool) then openBuild(target, areaTool, tool) end
        end)
        if not ok then
            print("[ACSMobileBuildCopy] " .. tostring(reason))
            world:ShowMsgBox("当前无法打开此建造项，请从游戏的建造菜单重新选取。", b.title)
        end
    end)
    return b
end

local function update()
    local game = CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local ui = game and game.UIInfo
    if ui ~= host then clear();host = ui end
    if not ui or ui.isDisposed then return end
    local target, areaTool = selected()
    if target ~= shown then
        entry = target and lookup(target, areaTool)
        shown = target
    end
    local visible = target ~= nil and not not available(entry, target, areaTool)
    if visible and (not button or button.isDisposed) then button = attach(ui) end
    if button and not button.isDisposed then
        button.visible = visible
        if visible then
            local title = areaTool and areaTool.title or "复制建筑"
            if button.title ~= title then button.title = title end
            GameMain.ACSRightButton(ui, button, 44)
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
        if nextCheck and now < nextCheck and now >= nextCheck - 0.2 then return end
        nextCheck = now + 0.2
    end
    local ok, why = pcall(update)
    if not ok then
        if button and not button.isDisposed then button.visible = false end
        if self.lastError ~= tostring(why) then
            self.lastError = tostring(why)
            print("[ACSMobileBuildCopy] " .. self.lastError)
        end
    end
end

function build:OnLoad()
    clear()
end

function build:OnLeave()
    active = false
    clear()
end
