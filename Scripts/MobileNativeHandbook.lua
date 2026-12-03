local mod = GameMain:GetMod("ACSNativeHandbook")
local view, nextPoll, active = nil, 0, true
local title = "葵花手册"
local roots = {ACSSunflower_XC1=true, ACSSunflower_XC2=true, ACSSunflower_XC3=true, ACSSunflower_XC5=true}

local function make(resource)
    return CS.FairyGUI.UIPackage.CreateObject("InGame", resource)
end

local function dispose(obj)
    if obj and not obj.isDisposed then obj:RemoveFromParent(); obj:Dispose() end
end

local function alive(v)
    return view == v and not v.window.isDisposed and v.window.isShowing and v.window.contentPane == v.pane
end

local function setPosition(widget, pos)
    if widget.scrollPane then widget.scrollPane:SetPosY(pos or 0, false) end
end

-- RichTextHelp is a fixed viewport. Its inner rich text field must take its
-- width from that viewport and grow vertically after FairyGUI wraps the text.
local function measure(v)
    local body, field = v.body, v.field
    local width = body.scrollPane.viewWidth
    if width > 0 then field.width = width end
    field.singleLine = false
    field.autoSize = CS.FairyGUI.AutoSizeType.Height
    local height = field.textHeight
    if height and height > field.height then field.height = math.ceil(height) end
    body:EnsureBoundsCorrect()
    v.measuredWidth = width
end

local function showText(v, text)
    v.lastText, v.body.text = text, text
    measure(v)
    setPosition(v.body)
end

-- Use a separate instance of the stock scroll list. Wnd_Help pools and rebinds
-- every row of its own list on search, so custom callbacks must never enter it.
local function directory(v)
    if not v.list then
        local skin = make("WindowHelp")
        local list = skin:GetChild("menu")
        if list.relations then list.relations:ClearAll() end
        list:RemoveFromParent()
        skin:Dispose()
        v.pane:AddChild(list)
        list.name = "ACSHandbookMenu"
        v.list = list
        v.sections = CS.FairyGUI.GComponent()
        v.sections.name = "ACSHandbookSections"
        v.pane:AddChild(v.sections)
    end
    return v.list
end

local function align(v, force)
    local menu = v.menu
    local h = math.min(44, menu.y)
    v.entry:SetXY(menu.x, math.max(0,menu.y-h-3))
    v.entry:SetSize(menu.width, h)
    if not v.list then return end
    if not force and menu.x == v.navX and menu.y == v.navY and menu.width == v.navWidth and menu.height == v.navHeight then return end
    v.navX, v.navY, v.navWidth, v.navHeight = menu.x, menu.y, menu.width, menu.height
    -- Reserve at least half the native column for the independently scrollable
    -- articles, even on short landscape layouts. Category buttons stay in reach.
    local count = v.sections.numChildren
    local cell = math.min(44, math.max(1, math.floor(menu.height/(2*math.max(1,count)+1))))
    local band = cell*count
    v.sections:SetXY(menu.x, menu.y)
    v.sections:SetSize(menu.width, band)
    for i=0,count-1 do
        local item = v.sections:GetChildAt(i)
        item:SetXY(0, i*cell)
        item:SetSize(menu.width, cell)
        item:GetChild("n19"):SetSize(menu.width, cell)
    end
    local offset = band + 4
    v.list:SetXY(menu.x, menu.y+offset)
    v.list:SetSize(menu.width, math.max(1, menu.height-offset))
end

local function reset(v)
    local list = directory(v)
    if not v.open then
        v.previous = v.body.text
        v.scroll = v.body.scrollPane.posY
        v.originalField = {width=v.field.width, height=v.field.height,
            autoSize=v.field.autoSize, singleLine=v.field.singleLine}
    end
    v.open = true
    v.revision = v.revision + 1
    align(v)
    list.visible, v.sections.visible, v.menu.visible = true, true, false
    v.entry.title = v.fromConnector and "返回连接器" or "返回游戏帮助"
    while v.sections.numChildren > 0 do v.sections:RemoveChildAt(v.sections.numChildren-1, true) end
    while list.numChildren > 0 do list:RemoveChildAt(list.numChildren-1, true) end
    setPosition(list)
end

local function row(v, list, label, action, indent)
    local item = make("HelpMenuItem")
    local btn = item:GetChild("n19")
    local children = item:GetChild("childitem")
    children.visible = false
    list:AddChild(item)
    item:SetSize(list.viewWidth or list.width, btn.height)
    if indent then
        btn:SetXY(indent, btn.y)
        btn:SetSize(item.width-indent, btn.height)
    end
    btn.title = label
    local revision = v.revision
    btn.onClick:Add(function()
        if alive(v) and v.open and revision==v.revision then action() end
    end)
    return btn
end

local function finish(v)
    align(v, true)
    v.list:EnsureBoundsCorrect()
    setPosition(v.list)
end

local function entryTitle(v)
    return v.results and title.."（"..#v.results.."）" or title
end

local function original(v)
    if v.open then
        v.revision = v.revision + 1
        v.list.visible, v.sections.visible, v.menu.visible = false, false, true
        local saved = v.originalField
        v.field.autoSize, v.field.singleLine = saved.autoSize, saved.singleLine
        v.field:SetSize(saved.width, saved.height)
        if v.body.text == v.lastText then
            v.body.text = v.previous
            v.body:EnsureBoundsCorrect()
            setPosition(v.body, v.scroll)
        end
        v.open, v.previous, v.lastText = false, nil, nil
    end
    v.entry.title = entryTitle(v)
end

local function contents()
    return GameMain:GetMod("ACSMobileSunflowerHandbook"):Contents()
end

local function read(v, topic)
    if v.currentRow then v.currentRow.selected = false end
    v.currentRow = v.topicRows[topic]
    v.currentRow.selected = true
    local text = topic.body
    if text ~= topic.label and text:sub(1,#topic.label+1) ~= topic.label.."\n" then
        text = topic.label.."\n\n"..text
    end
    showText(v, text)
end

-- Keep the four section shortcuts together above the current set of articles.
-- Selecting an article only touches the right pane, preserving the reader's
-- left-hand scroll position and the buttons underneath their finger.
local function topics(v, section, matches, initial)
    reset(v)
    v.currentRow, v.topicRows = nil, {}
    for _,group in ipairs(contents()) do
        local btn = row(v, v.sections, group.label, function() topics(v, group) end)
        btn.selected = group == section
    end
    local items = matches or section.topics
    for _,topic in ipairs(items) do
        v.topicRows[topic] = row(v, v.list, topic.label, function() read(v, topic) end, 10)
    end
    finish(v)
    if initial or items[1] then read(v, initial or items[1]) else showText(v, "没有找到相关篇目。") end
end

local function home(v)
    topics(v, contents()[1])
end

local function find(query)
    local results = {}
    for _,section in ipairs(contents()) do
        local sectionMatch = section.label:lower():find(query, 1, true)
        for _,topic in ipairs(section.topics) do
            if sectionMatch or topic.label:lower():find(query,1,true) or topic.body:lower():find(query,1,true) then
                results[#results+1] = topic
            end
        end
    end
    return results
end

local function search(v)
    if not alive(v) then return end
    local query = (v.input.title or ""):match("^%s*(.-)%s*$"):lower()
    local reading = v.open
    original(v)
    v.query, v.results = query, nil
    if query == title or query == "葵花宝典" or query == "葵花" or (v.fromConnector and query == "") then
        home(v)
    elseif query ~= "" then
        local results = find(query)
        if #results > 0 then v.results = results end
        if v.fromConnector or (reading and v.results) then topics(v, nil, results)
        else v.entry.title = entryTitle(v) end
    else
        v.entry.title = entryTitle(v)
    end
end

-- Native searches may include the XML guide alongside the game's own results.
-- Listen on the list, not on pooled result buttons which Wnd_Help rebinds.
local function nativeResult(v, event)
    if not alive(v) or v.open or v.query == "" then return end
    local hit = event.initiator
    if not hit then return end
    local ok, owner = pcall(function() return hit.gOwner end)
    if ok and owner then hit = owner end
    while hit and hit ~= v.menu do
        local id = hit.data
        if type(id) == "string" and id:match("^ACSSunflower_") then
            for _,group in ipairs(contents()) do
                if group.id == id then topics(v, group); return end
                for _,topic in ipairs(group.topics) do
                    if topic.id == id then topics(v, group, nil, topic); return end
                end
            end
            return
        end
        hit = hit.parent
    end
end

-- The XML/native index can already contain our four sections. Their ordinary
-- root rows are redundant with the fixed entry, but remain useful in native search.
local function syncRoots(v)
    local hidden = {}
    for i=0,v.menu.numChildren-1 do
        local item = v.menu:GetChildAt(i)
        local header = item:GetChild("n19")
        local id = header and header.data
        if v.query=="" and roots[id] then
            if item.visible or v.hidden[item] then
                hidden[item] = true
                item.visible = false
            end
        end
    end
    for item in pairs(v.hidden) do
        if not hidden[item] and not item.isDisposed then item.visible = true end
    end
    v.hidden = hidden
    if next(hidden) then v.menu.foldInvisibleItems = true
    else v.menu.foldInvisibleItems = v.originalFold end
end

local function detach(notify)
    local v = view
    if not v then return end
    view = nil
    if not v.pane.isDisposed then
        original(v)
        for item in pairs(v.hidden) do if not item.isDisposed then item.visible = true end end
        v.menu.foldInvisibleItems = v.originalFold
        v.menu.onClick:Remove(v.onNativeResult)
        v.search.onClick:Remove(v.onSearch)
        if v.submit then v.submit:Remove(v.onSearch) end
        if v.removed then v.removed:Remove(v.onRemove) end
    end
    dispose(v.entry)
    dispose(v.list)
    dispose(v.sections)
    if v.owned and not v.window.isDisposed then
        -- Let FairyGUI finish removing the pane before disposing its window.
        mod.closedWindow = v.window
    end
    if notify and v.returnToMenu then v.returnToMenu() end
end

local function attach(w, pane)
    local menu, body, button, input = pane:GetChild("menu"), pane:GetChild("Text"), pane:GetChild("search"), pane:GetChild("F")
    if not menu or not body or not button or not input then return end
    local url = pane.resourceURL
    if url and url~="" and url~="ui://0xrxw6g79fbec4" and url~=CS.FairyGUI.UIPackage.GetItemURL("InGame","WindowHelp") then return end
    if not menu.asList or not body.asLabel or not body.scrollPane or not button.asButton or not input.asLabel then return end
    local textField = body:GetChild("title")
    if not textField or not textField.asRichTextField then return end
    local entry = make("HelpItemBnt")
    local v = {window=w, pane=pane, menu=menu, body=body, search=button, input=input,
        entry=entry, field=textField.asRichTextField, originalFold=menu.foldInvisibleItems, hidden={}, query="", revision=0}
    view = v
    entry.name, entry.title = "ACSHandbookEntry", title
    pane:AddChild(entry)
    entry.onClick:Add(function()
        if not alive(v) then return end
        if v.fromConnector then
            w:Hide()
            if view == v and not w.isShowing then detach(true) end
        elseif v.open then original(v)
        elseif v.results then topics(v, nil, v.results)
        else home(v) end
    end)
    v.onNativeResult = function(event) nativeResult(v, event) end
    menu.onClick:Add(v.onNativeResult)
    v.onSearch = function() search(v) end
    button.onClick:Add(v.onSearch)
    local field = input:GetChild("title")
    v.submit = field and field.asTextInput and field.asTextInput.onSubmit
    if v.submit then v.submit:Add(v.onSearch) end
    v.removed = pane.onRemovedFromStage
    v.onRemove = function() if view==v then detach(true) end end
    if v.removed then v.removed:Add(v.onRemove) end
end

local function collectWindow()
    local closed = mod.closedWindow
    if closed then
        mod.closedWindow = nil
        if not closed.isDisposed then closed:Dispose() end
    end
end

function mod:OpenFromConnector(returnToMenu)
    collectWindow()
    if view and not alive(view) then detach() end
    if not view then
        -- The stock ShowHelp opens the actual game window first, then checks
        -- the supplied key. An empty key leaves its ordinary topics intact.
        pcall(function() CS.Wnd_Help.ShowHelp("") end)
        local w = CS.FairyGUI.GRoot.inst:GetTopWindow()
        if w and w.isShowing and w.contentPane then attach(w, w.contentPane) end
    end
    if not view then
        local pane = make("WindowHelp").asCom
        local w = CS.FairyGUI.Window()
        w.contentPane, w.modal = pane, true
        local frame = pane:GetChild("frame")
        w.closeButton = frame:GetChild("n5")
        -- These launch other game windows only in the stock Wnd_Help.
        for _,name in ipairs({"boss", "n186", "n103"}) do
            local item = pane:GetChild(name)
            if item then item.visible = false end
        end
        w:Show()
        w:Center()
        attach(w, pane)
        if not view then w:Hide(); w:Dispose(); error("当前游戏版本缺少手册阅读组件。") end
        view.owned = true
    end
    view.fromConnector, view.returnToMenu = true, returnToMenu
    home(view)
    return true
end

local function update()
    collectWindow()
    if view and not alive(view) then detach(true) end
    if not view then
        local w = CS.FairyGUI.GRoot.inst:GetTopWindow()
        if not w or w.isDisposed or not w.isShowing or not w.contentPane then return end
        attach(w, w.contentPane)
    end
    if view then
        align(view)
        if view.open and view.measuredWidth ~= view.body.scrollPane.viewWidth then measure(view) end
        syncRoots(view)
    end
end

function mod:OnRender()
    if not active then return end
    local clock = CS.UnityEngine and CS.UnityEngine.Time
    local now = clock and clock.realtimeSinceStartup
    if type(now)~="number" then return end
    if now < nextPoll and now >= nextPoll-0.15 then return end
    nextPoll = now + 0.15
    local ok, err = pcall(update)
    if not ok then
        pcall(detach)
        if self.lastError ~= tostring(err) then self.lastError=tostring(err); print("[原生帮助手册] "..self.lastError) end
    end
end

function mod:OnEnter() active=true; nextPoll=0 end
function mod:OnLeave()
    active=false
    local owned = view and view.owned and view.window
    detach()
    if owned and not owned.isDisposed and owned.isShowing then owned:Hide() end
    collectWindow()
end
