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

local function showText(v, text)
    v.lastText = text
    v.body.text = text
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
    end
    return v.list
end

local function align(v)
    local menu = v.menu
    local h = math.min(44, menu.y)
    v.entry:SetXY(menu.x, math.max(0,menu.y-h-3))
    v.entry:SetSize(menu.width, h)
    if v.list then
        v.list:SetXY(menu.x, menu.y)
        v.list:SetSize(menu.width, menu.height)
    end
end

local function reset(v)
    local list = directory(v)
    if not v.open then
        v.previous = v.body.text
        v.scroll = v.body.scrollPane and v.body.scrollPane.posY or 0
    end
    v.open = true
    v.revision = v.revision + 1
    align(v)
    list.visible, v.menu.visible = true, false
    v.entry.title = "返回游戏帮助"
    while list.numChildren > 0 do list:RemoveChildAt(list.numChildren-1, true) end
    setPosition(list)
end

local function row(v, label, action)
    local list = v.list
    local item = make("HelpMenuItem")
    local btn = item:GetChild("n19")
    local children = item:GetChild("childitem")
    children.visible = false
    list:AddChild(item)
    item:SetSize(list.viewWidth or list.width, btn.height)
    btn.title = label
    local revision = v.revision
    btn.onClick:Add(function()
        if alive(v) and v.open and revision==v.revision then action() end
    end)
end

local function finish(v)
    v.list:EnsureBoundsCorrect()
    setPosition(v.list)
end

local function entryTitle(v)
    return v.results and title.."（"..#v.results.."）" or title
end

local function original(v)
    if v.open then
        v.revision = v.revision + 1
        v.list.visible, v.menu.visible = false, true
        if v.body.text == v.lastText then
            v.body.text = v.previous
            setPosition(v.body, v.scroll)
        end
        v.open, v.previous, v.lastText = false, nil, nil
    end
    v.entry.title = entryTitle(v)
end

local function article(v, topic, index, back)
    reset(v)
    row(v, "返回篇目", back)
    local function display(page)
        local heading, text = page[3], page[4]
        if text:sub(1,#heading+1) ~= heading.."\n" then text = heading.."\n\n"..text end
        showText(v, text)
    end
    for i,page in ipairs(topic.pages) do
        row(v, "第 "..i.." 页", function() display(page) end)
    end
    display(topic.pages[index])
    finish(v)
end

local home
local function topics(v, label, items, scroll)
    reset(v)
    row(v, "返回手册目录", function() home(v) end)
    for _,item in ipairs(items) do
        local topic = item.topic or item
        row(v, topic.label, function()
            local at = v.list.scrollPane.posY
            article(v, topic, item.index or 1, function() topics(v, label, items, at) end)
        end)
    end
    showText(v, label.."\n\n从左侧选择篇目阅读。")
    finish(v)
    if scroll then setPosition(v.list,scroll) end
end

local function contents()
    return GameMain:GetMod("ACSMobileSunflowerHandbook"):Contents()
end

home = function(v)
    reset(v)
    for _,section in ipairs(contents()) do
        row(v, section.label, function() topics(v, section.label, section.topics) end)
    end
    showText(v, title.."\n\n从左侧选择栏目。\n\n原作　画面好难看\n更新　林夜无霜（Sarinee）")
    finish(v)
end

local function find(query)
    local results = {}
    for _,section in ipairs(contents()) do
        local sectionMatch = section.label:lower():find(query, 1, true)
        for _,topic in ipairs(section.topics) do
            for i,page in ipairs(topic.pages) do
                if sectionMatch or page[3]:lower():find(query,1,true) or page[4]:lower():find(query,1,true) then
                    results[#results+1] = {topic=topic, index=i}
                    break
                end
            end
        end
    end
    return #results>0 and results or nil
end

local function search(v)
    if not alive(v) then return end
    local query = (v.input.title or ""):match("^%s*(.-)%s*$"):lower()
    original(v)
    v.query, v.results = query, nil
    if query == title or query == "葵花宝典" or query == "葵花" then
        home(v)
    else
        if query ~= "" then v.results = find(query) end
        v.entry.title = entryTitle(v)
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

local function detach()
    local v = view
    if not v then return end
    view = nil
    if not v.pane.isDisposed then
        original(v)
        for item in pairs(v.hidden) do if not item.isDisposed then item.visible = true end end
        v.menu.foldInvisibleItems = v.originalFold
        v.search.onClick:Remove(v.onSearch)
        if v.submit then v.submit:Remove(v.onSearch) end
        if v.removed then v.removed:Remove(v.onRemove) end
    end
    dispose(v.entry)
    dispose(v.list)
end

local function attach(w, pane)
    local menu, body, button, input = pane:GetChild("menu"), pane:GetChild("Text"), pane:GetChild("search"), pane:GetChild("F")
    if not menu or not body or not button or not input then return end
    local url = pane.resourceURL
    if url and url~="" and url~="ui://0xrxw6g79fbec4" and url~=CS.FairyGUI.UIPackage.GetItemURL("InGame","WindowHelp") then return end
    if not menu.asList or not body.asLabel or not button.asButton or not input.asLabel then return end
    local entry = make("HelpItemBnt")
    local v = {window=w, pane=pane, menu=menu, body=body, search=button, input=input,
        entry=entry, originalFold=menu.foldInvisibleItems, hidden={}, query="", revision=0}
    view = v
    entry.name, entry.title = "ACSHandbookEntry", title
    pane:AddChild(entry)
    entry.onClick:Add(function()
        if not alive(v) then return end
        if v.open then original(v)
        elseif v.results then topics(v, "手册搜索 · "..v.query, v.results)
        else home(v) end
    end)
    v.onSearch = function() search(v) end
    button.onClick:Add(v.onSearch)
    local field = input:GetChild("title")
    v.submit = field and field.asTextInput and field.asTextInput.onSubmit
    if v.submit then v.submit:Add(v.onSearch) end
    v.removed = pane.onRemovedFromStage
    v.onRemove = function() if view==v then detach() end end
    if v.removed then v.removed:Add(v.onRemove) end
end

local function update()
    if view and not alive(view) then detach() end
    if not view then
        local w = CS.FairyGUI.GRoot.inst:GetTopWindow()
        if not w or w.isDisposed or not w.isShowing or not w.contentPane then return end
        attach(w, w.contentPane)
    end
    if view then align(view); syncRoots(view) end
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
function mod:OnLeave() active=false; detach() end
