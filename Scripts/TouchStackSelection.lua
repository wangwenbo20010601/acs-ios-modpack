local hud = GameMain:GetMod("TouchStackSelection")
local core = GameMain:GetMod("TouchStackMove")
local button, host, shownMap, shownKind, shownItem, nextCheck
local active = false

local function hide()
    shownMap, shownKind, shownItem = nil, nil, nil
    if button and not button.isDisposed then button.visible = false end
end

local function release()
    hide()
    if button and not button.isDisposed then button:Dispose() end
    button, host = nil, nil
end

local function otherMode(selectMode)
    local xw = CS.XiaWorld
    local logic = xw.UILogicMgr and xw.UILogicMgr.Instance
    if not logic or type(logic.GetCurMode) ~= "function" then return false end
    local mode = logic:GetCurMode()
    return mode and mode ~= selectMode and mode.Mode ~= xw.g_emUILogicMode.Select
end

local function current()
    local xw = CS.XiaWorld
    local game = CS.Wnd_GameMain.Instance
    local ui = game and game.UIInfo
    local map = xw.World.Instance and xw.World.Instance.map
    local selectMode = xw.UILogicMode_Select and xw.UILogicMode_Select.Instance
    local list = selectMode and selectMode.SelectThings
    if not ui or not map or not list then return end
    local count = core:NumberValue(list.Count, "SelectThings.Count")
    if count == 0 then return end
    local ok, blocked = pcall(otherMode, selectMode)
    if ok and blocked then return end
    local itemType = xw.g_emThingType.Item
    if count == 1 then
        local item = list[0]
        if item and item.IsValid and item.AtG and item.map == map and item.ThingType == itemType
            and core:NumberValue(item.Count, "Count") >= 2 then
            return ui, map, "split", item
        end
    else
        -- The complete list is only copied when tapped, even for hundreds of selected stacks.
        local found = 0
        for i = 0, count - 1 do
            local item = list[i]
            if item and item.IsValid and item.AtG and item.map == map and item.ThingType == itemType then
                found = found + 1
                if found == 2 then return ui, map, "merge", nil, list end
            end
        end
    end
end

local function click()
    local ui, map, kind, item, list = current()
    if not active or not kind or ui ~= host or map ~= shownMap or kind ~= shownKind
        or (kind == "split" and item ~= shownItem) then
        hide()
        return
    end
    if kind == "split" then
        core:Run("split", item)
    else
        local ids = core:SnapshotSelected(map, list)
        if #ids >= 2 then core:MergeSelected(ids, map) end
    end
end

local function create(ui)
    -- This is the native action button used by the mobile connector's command list.
    local ok, obj = pcall(UIPackage.CreateObjectFromURL, "ui://ncbwb41mv6076")
    local b = ok and obj and obj.asButton
    if b then
        b:SetSize(140, 48)
    else
        if ok and obj then obj:Dispose() end
        b = UIPackage.CreateObject("Jai_HotkeyAdapter", "OpenButton")
    end
    if not b then error("无法创建物品操作按钮") end
    button, host = b, ui
    b.name = "ACSGroundSelectionAction"
    ui:AddChild(b)
    b.onClick:Add(function()
        if b ~= button then return end
        local ok, err = pcall(click)
        if not ok then world:ShowMsgBox("处理选中物品失败。\n"..tostring(err), "地面物品") end
    end)
end

local function commandOrigin(ui)
    local panel = ui:GetChild("thinginfo")
    local row = panel and panel:GetChild("cmdbnts")
    if not row or not row.visible or not panel.visible then return end
    local top = ui:GlobalToLocal(row:LocalToGlobal(CS.UnityEngine.Vector2(row.width / 2, 0)))
    return top.x, top.y
end

local function refresh()
    local ui, map, kind, item = current()
    if not kind then hide(); return end
    if host ~= ui or not button or button.isDisposed then
        release()
        create(ui)
    end
    local title=kind == "split" and "拆分一个" or "合并同类"
    if button.title~=title then button.title=title end
    if not button.visible then button.visible=true end
    shownKind, shownMap, shownItem = kind, map, item
    if GameMain.ACSRightButton then GameMain.ACSRightButton(ui,button,20);return end
    local ok, x, y = pcall(commandOrigin, ui)
    if not ok or not x or y < ui.height * 0.40 or y > ui.height then
        -- A phone layout can use another name for its native command strip.
        x, y = ui.width / 2, ui.height * 0.78
    end
    button:SetXY(math.max(0, math.min(ui.width-button.width, x-button.width/2)),
                 math.max(0, y-button.height-8))
end

function hud:OnEnter() active, nextCheck = true, nil end
function hud:OnLeave() active, nextCheck = false, nil; release() end
function hud:OnRender()
    if not active then return end
    local now = CS.UnityEngine.Time and CS.UnityEngine.Time.realtimeSinceStartup
    if type(now) == "number" then
        if nextCheck and now < nextCheck and now >= nextCheck - 0.2 then return end
        nextCheck = now + 0.2
    end
    local ok, err = pcall(refresh)
    if not ok then
        hide()
        local message = tostring(err)
        if self.lastError ~= message then print("[TouchStackSelection] "..message); self.lastError = message end
    end
end
