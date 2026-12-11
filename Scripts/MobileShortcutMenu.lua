local menu = GameMain:GetMod("ACSMobileShortcutMenu")
local running, view, nextPoll = false, nil, 0
local prefix = "ACSCommunityIOS.Connector."
local folded, rememberedY = {}, nil

local function preference(key, fallback)
    local prefs = CS.UnityEngine.PlayerPrefs
    return prefs and prefs.GetInt(prefix..key, fallback) or fallback
end

local function remember(key, value)
    local prefs = CS.UnityEngine.PlayerPrefs
    if prefs then prefs.SetInt(prefix..key, value); prefs.Save() end
end

local function isFolded(name)
    if folded[name] == nil then folded[name] = preference("Fold."..name, 0) == 1 end
    return folded[name]
end

local function readScroll(v)
    if v.ready and not v.list.isDisposed then
        v.lastY = math.max(0, math.floor(v.list.scrollPane.posY + 0.5))
    end
end

local function commitScroll(v)
    if v.lastY ~= nil and v.lastY ~= rememberedY then
        remember("ScrollY", v.lastY)
        rememberedY = v.lastY
    end
end

local function usable(v)
    return view == v and not v.window.isDisposed and v.window.isShowing and v.window.contentPane == v.pane
end

local function styleLabel(label, size)
    local gui = CS.FairyGUI
    label.singleLine = true
    label.autoSize = gui.AutoSizeType.Shrink
    label.align = gui.AlignType.Center
    label.verticalAlign = gui.VertAlignType.Middle
    local fmt = label.textFormat
    fmt.size = size
    label.textFormat = fmt
end

local function prepareButton(button, name)
    local label = assert(button:GetTextField(), "快捷按钮缺少标题")
    -- The stock AutoSizeButton sizes *itself* from the title's width.
    -- Turn off just that relation so the title can shrink inside a fixed-width cell.
    button:RemoveRelation(label, CS.FairyGUI.RelationType.Width)
    styleLabel(label, 18)
    button.title = name
    return label
end

local function buttonFor(v, section, name)
    local button = section.sub:AddItemFromPool()
    local label = prepareButton(button, name)
    button.onClick:Add(function()
        if not usable(v) or v.byName[section.name] ~= section or isFolded(section.name) then return end
        local group = v.adapter.data and v.adapter.data:get(section.name)
        local run = group and group:get(name)
        if run then
            v.returnTicket = nil
            readScroll(v)
            commitScroll(v)
            local ok, err = pcall(run)
            if not ok then world:ShowMsgBox(tostring(err), "快捷键连接器") end
        end
    end)
    section.buttons[#section.buttons+1] = {name=name, button=button, label=label}
end

local function viewportWidth(list)
    return math.floor(math.min(list.width, list.viewWidth or list.scrollPane.viewWidth or list.width))
end

local function layout(v)
    local width = math.max(1, viewportWidth(v.list))
    local inset = math.min(16, math.floor(width / 12))
    local inner = math.max(1, width - 2*inset)
    local gap, height = 6, 38
    local cols = math.min(3, math.max(1, math.floor((inner+gap)/160)))
    local cell = math.floor((inner-(cols-1)*gap)/cols)
    for _,s in ipairs(v.sections) do
        local closed = isFolded(s.name)
        s.nameLabel.text = (closed and "▶  " or "▼  ")..s.name
        s.nameLabel:SetXY(inset, 4)
        s.nameLabel:SetSize(inner, 36)
        s.header:SetSize(width, 44)
        s.sub:SetXY(inset, 44)
        s.sub.columnGap, s.sub.lineGap = gap, gap
        s.sub.autoResizeItem = false
        local lines = math.ceil(#s.buttons/cols)
        local subHeight = lines*height + math.max(0, lines-1)*gap
        for _,entry in ipairs(s.buttons) do
            entry.button:SetSize(cell, height)
            entry.label:SetXY(4, 0)
            entry.label:SetSize(math.max(1, cell-8), height)
        end
        s.sub:SetSize(inner, subHeight)
        s.sub.visible = not closed
        -- The template's bottom-ext relation is evaluated when the sublist resizes.
        -- Give closed groups just the header even when they still contain buttons.
        s.row:SetSize(width, 44 + (closed and 0 or subHeight+7))
    end
    v.width = width
    v.list:EnsureBoundsCorrect()
end

local function addSection(v, name)
    local row = v.list:AddItemFromPool()
    local s = {name=name, row=row, buttons={}}
    v.sections[#v.sections+1] = s
    v.byName[name] = s
    s.nameLabel = assert(row:GetChild("name"), "快捷栏目缺少名称")
    s.sub = assert(row:GetChild("list"), "快捷栏目缺少按钮列表")
    s.nameLabel.autoSize = CS.FairyGUI.AutoSizeType.Shrink
    s.nameLabel.singleLine = true
    -- A skin may include design-time sample children; active rows only contain registrations.
    while s.sub.numChildren > 0 do s.sub:RemoveChildAt(s.sub.numChildren-1, true) end
    local header = CS.FairyGUI.GComponent()
    s.header = header
    header.name, header.opaque = "ACSShortcutHeader", true
    row:AddChild(header)
    header.onClick:Add(function()
        if not usable(v) or v.byName[name] ~= s then return end
        local y = v.list.scrollPane.posY
        folded[name] = not isFolded(name)
        remember("Fold."..name, folded[name] and 1 or 0)
        layout(v)
        v.list.scrollPane:SetPosY(y, false)
        readScroll(v)
        commitScroll(v)
    end)
    return s
end

local function clearSections(v)
    for _,s in ipairs(v.sections) do
        if not s.row.isDisposed then
            s.row:RemoveFromParent()
            s.row:Dispose()
        end
    end
    v.sections, v.byName = {}, {}
end

local function matchesRegistry(v)
    local count = 0
    if v.adapter.data then
        for name,actions in v.adapter.data:getOrderedPairs() do
            count = count+1
            local s = v.sections[count]
            if not s or s.name ~= name then return false end
            local n = 0
            for action in actions:getOrderedPairs() do
                n = n+1
                if not s.buttons[n] or s.buttons[n].name ~= action then return false end
            end
            if n ~= #s.buttons then return false end
        end
    end
    return count == #v.sections
end

local function refresh(v, first)
    local y = (first or not v.ready) and rememberedY or v.list.scrollPane.posY
    local changed = not matchesRegistry(v)
    if changed then
        clearSections(v)
        if v.adapter.data then
            for name, actions in v.adapter.data:getOrderedPairs() do
                local section = addSection(v, name)
                for action in actions:getOrderedPairs() do buttonFor(v, section, action) end
            end
        end
    end
    if changed or first or viewportWidth(v.list) ~= v.width then
        layout(v)
        if #v.sections > 0 then v.list.scrollPane:SetPosY(y or 0, false) end
    end
    v.ready = #v.sections > 0
    readScroll(v)
end

local function fitWindow(v)
    local w = v.window
    local parent = w.parent
    if not parent or parent.width <= 0 or parent.height <= 0 or w.width <= 0 or w.height <= 0 then return end
    local factor = math.min(1, parent.width/(w.width*v.baseX), parent.height/(w.height*v.baseY))
    local sx, sy = v.baseX*factor, v.baseY*factor
    if w.scaleX ~= sx or w.scaleY ~= sy then w:SetScale(sx, sy) end
    -- Clamp transformed bounds; the native window can have a centre pivot.
    local bounds = w:TransformRect(CS.UnityEngine.Rect(0,0,w.width,w.height), parent)
    local x = math.max(0, math.min(parent.width-bounds.width, bounds.x))
    local y = math.max(0, math.min(parent.height-bounds.height, bounds.y))
    if math.abs(x-bounds.x) > 0.1 or math.abs(y-bounds.y) > 0.1 then
        w:SetXY(w.x+x-bounds.x, w.y+y-bounds.y)
    end
end

local function detach()
    local v = view
    view = nil
    if not v then return end
    if GameMain.ACSUntrackWindow then GameMain.ACSUntrackWindow(v.window) end
    local list = v.list
    if v.showing and not list.isDisposed then readScroll(v) end
    commitScroll(v)
    if not list.isDisposed then
        if v.onEnd then list.scrollPane.onScrollEnd:Remove(v.onEnd) end
        if v.onHide then list.onRemovedFromStage:Remove(v.onHide) end
    end
    if v.backButton and not v.backButton.isDisposed then v.backButton:Dispose() end
    clearSections(v)
    for _,row in ipairs(v.original) do
        if not row.isDisposed then
            if list.isDisposed then row:Dispose() else list:AddChild(row) end
        end
    end
    if not v.window.isDisposed and v.window.scaleX and (v.window.scaleX ~= v.baseX or v.window.scaleY ~= v.baseY) then
        v.window:SetScale(v.baseX, v.baseY)
    end
end

local function attach(v)
    local list = v.list
    if rememberedY == nil then rememberedY = preference("ScrollY", 0) end
    -- The frame leaves a fixed band above the scroll viewport. Keep Back in
    -- that band so it stays reachable even at the bottom of a long list.
    local back = assert(UIPackage.CreateObjectFromURL("ui://ncbwb41mv6076").asButton)
    v.backButton = back
    back.name = "ACSShortcutBack"
    local label = prepareButton(back, "返回上级")
    back:SetSize(108, 38)
    label:SetXY(4, 0)
    label:SetSize(100, 38)
    back:SetXY(list.x, math.max(0, (list.y-back.height)/2))
    v.pane:AddChild(back)
    back.onClick:Add(function()
        if not usable(v) then return end
        readScroll(v)
        commitScroll(v)
        v.returnTicket = nil
        v.holder:Hide()
    end)
    -- Retain untouched upstream rows (and their listeners) for a clean fallback.
    while list.numChildren > 0 do
        local row = list:GetChildAt(0)
        list:RemoveChild(row)
        v.original[#v.original+1] = row
    end
    refresh(v, true)
    if list.scrollPane.onScrollEnd then
        v.onEnd = function() if usable(v) then readScroll(v); commitScroll(v) end end
        list.scrollPane.onScrollEnd:Add(v.onEnd)
    end
    if list.onRemovedFromStage then
        v.onHide = function()
            if view == v then readScroll(v); commitScroll(v); v.showing=false end
        end
        list.onRemovedFromStage:Add(v.onHide)
    end
end

local function track(v)
    if GameMain.ACSTrackWindow then
        GameMain.ACSTrackWindow(v.window,function()
            readScroll(v)
            commitScroll(v)
            v.returnTicket = nil
            v.holder:Hide()
        end)
    end
end

local function poll()
    local windows = GameMain:GetMod("Windows", true)
    local adapter = GameMain:GetMod("Jai_HotkeyAdapter", true)
    local holder = windows and windows.GetWindow and windows:GetWindow("ModListWindow")
    local w = holder and holder.window
    local pane = w and not w.isDisposed and w.contentPane
    if view and (view.window ~= w or view.pane ~= pane or view.list.isDisposed) then detach() end
    if not pane or not w.isShowing or not adapter then
        if view and view.showing then readScroll(view); commitScroll(view); view.showing=false end
        return
    end
    if not view then
        local list = pane:GetChild("list")
        if not list or not list.scrollPane or list.width <= 0 then return end
        view = {window=w, pane=pane, list=list, holder=holder, adapter=adapter, original={}, sections={}, byName={},
                baseX=w.scaleX or 1, baseY=w.scaleY or 1, showing=true}
        attach(view)
        track(view)
    else
        local reopened = not view.showing
        if reopened then view.returnTicket = nil;track(view) end
        view.showing = true
        refresh(view, reopened)
    end
    fitWindow(view)
end

-- Call inside a connector action, before hiding this window. Children own
-- the decision to return, so map shortcuts never reopen an unrelated panel.
function menu:CaptureReturn()
    local v = view
    if not v or not usable(v) then
        -- A native row can receive a tap before the first layout poll.
        local windows = GameMain:GetMod("Windows", true)
        local holder = windows and windows:GetWindow("ModListWindow")
        local w = holder and holder.window
        if not running or not w or w.isDisposed or not w.isShowing then return end
        local used = false
        return function()
            if used or not running or holder.window ~= w or w.isDisposed then return false end
            used = true
            holder:Show()
            return true
        end
    end
    readScroll(v)
    commitScroll(v)
    local ticket, y = {}, v.lastY or rememberedY or 0
    v.returnTicket = ticket
    return function()
        if not running or view ~= v or v.returnTicket ~= ticket or v.window.isDisposed
            or v.holder.window ~= v.window or v.window.contentPane ~= v.pane then return false end
        v.returnTicket = nil
        v.holder:Show()
        if not usable(v) then return false end
        v.showing = true
        refresh(v, true)
        v.list.scrollPane:SetPosY(y, false)
        readScroll(v)
        commitScroll(v)
        return true
    end
end

function menu:OnEnter() running=true; nextPoll=0 end
function menu:OnRender()
    if not running then return end
    local clock = CS and CS.UnityEngine and CS.UnityEngine.Time
    local now = clock and clock.realtimeSinceStartup
    if type(now) ~= "number" or now < nextPoll then return end
    nextPoll = now + 0.2
    local ok,err = pcall(poll)
    if not ok then
        pcall(detach)
        nextPoll = now + 2
        if self.lastError ~= tostring(err) then self.lastError=tostring(err); print("[快捷键连接器] "..self.lastError) end
    end
end
function menu:OnLeave() running=false; detach() end
