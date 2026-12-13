local menu = GameMain:GetMod("ACSMobileShortcutMenu")
local running, view, nextPoll = false, nil, 0
local prefix = "ACSCommunityIOS.Connector."
local folded, positions = {}, {}
local preferredMode, preferredTab
local refresh

local function preference(key, fallback)
    local prefs = CS.UnityEngine.PlayerPrefs
    return prefs and prefs.GetInt(prefix..key, fallback) or fallback
end

local function remember(key, value)
    local prefs = CS.UnityEngine.PlayerPrefs
    if prefs then prefs.SetInt(prefix..key, value); prefs.Save() end
end

local function isFolded(group)
    if folded[group.id] == nil then
        local old = preference("Fold."..group.name, 0)
        folded[group.id] = preference("FoldGroup."..group.id,old) == 1
    end
    return folded[group.id]
end

local function position(key)
    if positions[key] == nil then positions[key] = preference(key,0) end
    return positions[key]
end

local function readScroll(v)
    if v.ready and v.scrollKey and not v.list.isDisposed then
        v.lastY = math.max(0, math.floor(v.list.scrollPane.posY + 0.5))
    end
end

local function commitScroll(v)
    if v.scrollKey and v.lastY ~= nil and v.lastY ~= position(v.scrollKey) then
        remember(v.scrollKey,v.lastY)
        positions[v.scrollKey] = v.lastY
    end
end

local function usable(v)
    return view == v and not v.window.isDisposed and v.window.isShowing and v.window.contentPane == v.pane
end

local function tappable(v)
    return usable(v) and v.window.isTop~=false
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

local function sizeButton(button,label,width,height)
    button:SetSize(width,height)
    label:SetXY(4,0)
    label:SetSize(math.max(1,width-8),height)
end

-- Store registered identities, never translated captions or callbacks.
local pinned,recent
local function actionKey(a)
    local key=#a.source..":"..a.source..a.name
    return (key:gsub("%%","%%25"):gsub("\n","%%0A"):gsub("\r","%%0D"))
end

local function history(name)
    local prefs,values = CS.UnityEngine.PlayerPrefs,{}
    local saved=prefs and prefs.GetString and prefs.GetString(prefix..name,"") or ""
    for key in saved:gmatch("[^\n]+") do values[#values+1]=key end
    return values
end

local function indexOf(values,key)
    for i,value in ipairs(values) do if value==key then return i end end
end

local function updateHistory(values,name,key,limit)
    local i=indexOf(values,key)
    if limit and i==1 then return end
    if i then table.remove(values,i) end
    if limit then
        table.insert(values,1,key)
        if #values>limit then table.remove(values) end
    elseif not i then values[#values+1]=key end
    local prefs=CS.UnityEngine.PlayerPrefs
    if prefs and prefs.SetString then
        prefs.SetString(prefix..name,table.concat(values,"\n"))
        prefs.Save()
    end
end

local function quickActions(groups)
    local available,rows={},{}
    for _,group in ipairs(groups) do
        for _,a in ipairs(group.actions) do available[actionKey(a)]=a end
    end
    local function append(keys,mark)
        for _,key in ipairs(keys) do
            local a=available[key]
            if a then
                rows[#rows+1]={source=a.source,name=a.name,label=mark..a.label}
                available[key]=nil
            end
        end
    end
    append(pinned,"★ ")
    append(recent,"最近 · ")
    return rows
end

local function buttonFor(v, section, action)
    local button = section.sub:AddItemFromPool()
    local key=actionKey(action)
    local function title()
        return v.editing and ((indexOf(pinned,key) and "★ " or "☆ ")..action.label) or action.label
    end
    local label = prepareButton(button, title())
    label.singleLine = false
    button.tooltips = action.source.." · "..action.name
    button.onClick:Add(function()
        if not tappable(v) or v.byName[section.group.id] ~= section or not section.sub.visible then return end
        local group = v.adapter.data and v.adapter.data:get(action.source)
        local run = group and group:get(action.name)
        if run and v.editing then
            updateHistory(pinned,"Pinned",key)
            button.title=title()
            return
        end
        if run then
            v.returnTicket = nil
            readScroll(v)
            commitScroll(v)
            local ok, err = pcall(run)
            if ok then updateHistory(recent,"Recent",key,6) end
            if not ok then world:ShowMsgBox(tostring(err), "快捷键连接器") end
        end
    end)
    section.buttons[#section.buttons+1] = {button=button, label=label}
end

local function viewportWidth(list)
    return math.floor(math.min(list.width, list.viewWidth or list.scrollPane.viewWidth or list.width))
end

local function layout(v)
    local width = math.max(1, viewportWidth(v.list))
    local inset = math.min(16, math.floor(width / 12))
    local inner = math.max(1, width - 2*inset)
    local gap, height = 6, 44
    local cols = math.min(3, math.max(1, math.floor((inner+gap)/174)))
    local cell = math.floor((inner-(cols-1)*gap)/cols)
    local horizontal = v.mode=="horizontal"
    local heading = horizontal and 10 or 42
    for _,s in ipairs(v.sections) do
        local closed = not horizontal and isFolded(s.group)
        s.nameLabel.text = (closed and "▶  " or "▼  ")..s.group.name.."  "..#s.buttons.." 项"
        s.nameLabel.visible,s.header.visible = not horizontal,not horizontal
        s.nameLabel:SetXY(inset, 4)
        s.nameLabel:SetSize(inner, 34)
        s.header:SetSize(width, 42)
        s.sub:SetXY(inset, heading)
        s.sub.columnGap, s.sub.lineGap = gap, gap
        s.sub.autoResizeItem = false
        local lines = math.ceil(#s.buttons/cols)
        local subHeight = lines*height + math.max(0, lines-1)*gap
        for _,entry in ipairs(s.buttons) do sizeButton(entry.button,entry.label,cell,height) end
        s.sub:SetSize(inner, subHeight)
        s.sub.visible = not closed
        -- The template's bottom-ext relation is evaluated when the sublist resizes.
        -- Give closed groups just the header even when they still contain buttons.
        s.row:SetSize(width, heading + (closed and 0 or subHeight+8))
    end
    v.width = width
    v.list:EnsureBoundsCorrect()
end

local function addSection(v, group)
    local row = v.list:AddItemFromPool()
    local s = {group=group, row=row, buttons={}}
    v.sections[#v.sections+1] = s
    v.byName[group.id] = s
    s.nameLabel = assert(row:GetChild("name"), "快捷栏目缺少名称")
    s.sub = assert(row:GetChild("list"), "快捷栏目缺少按钮列表")
    s.nameLabel.autoSize = CS.FairyGUI.AutoSizeType.Shrink
    s.nameLabel.singleLine = true
    if s.sub.scrollPane then s.sub.scrollPane.touchEffect = false end
    -- A skin may include design-time sample children; active rows only contain registrations.
    while s.sub.numChildren > 0 do s.sub:RemoveChildAt(s.sub.numChildren-1, true) end
    local header = CS.FairyGUI.GComponent()
    s.header = header
    header.name, header.opaque = "ACSShortcutHeader", true
    row:AddChild(header)
    header.onClick:Add(function()
        if not tappable(v) or v.mode~="vertical" or v.byName[group.id] ~= s then return end
        local y = v.list.scrollPane.posY
        folded[group.id] = not isFolded(group)
        remember("FoldGroup."..group.id, folded[group.id] and 1 or 0)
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

local function getGroups(adapter)
    local model = GameMain:GetMod("ACSShortcutGroups",true)
    if model and model.Build then return model:Build(adapter) end
    local groups = {}
    if not adapter.data then return groups end
    for name,source in adapter.data:getOrderedPairs() do
        local group = {id=name,name=name,actions={}}
        for label in source:getOrderedPairs() do
            group.actions[#group.actions+1] = {source=name,name=label,label=label}
        end
        if #group.actions>0 then groups[#groups+1] = group end
    end
    return groups
end

local function sameGroups(before,after)
    if not before or #before~=#after then return false end
    for i,group in ipairs(after) do
        local old = before[i]
        if old.id~=group.id or old.name~=group.name or #old.actions~=#group.actions then return false end
        for j,action in ipairs(group.actions) do
            local base = old.actions[j]
            if base.source~=action.source or base.name~=action.name or base.label~=action.label then return false end
        end
    end
    return true
end

local function selectTab(id)
    preferredTab = id
    local prefs = CS.UnityEngine.PlayerPrefs
    if prefs and prefs.SetString then
        prefs.SetString(prefix.."Category",id)
        prefs.Save()
    end
end

local function control(parent,name,title,action)
    local button = assert(UIPackage.CreateObjectFromURL("ui://ncbwb41mv6076").asButton)
    button.name = name
    local label = prepareButton(button,title)
    parent:AddChild(button)
    button.onClick:Add(action)
    return {button=button,label=label}
end

local function caption(control,text,selected)
    local fmt = control.label.textFormat
    fmt.bold = selected
    control.label.textFormat = fmt
    control.button.title = (selected and "✓ " or "")..text
end

local function buildTabs(v)
    local tabs = v.tabs
    while tabs.numChildren>0 do tabs:GetChildAt(tabs.numChildren-1):Dispose() end
    v.tabButtons = {}
    if v.mode~="horizontal" or v.quick then return end
    for _,group in ipairs(v.groups) do
        local id = group.id
        local tab = control(tabs,"ACSShortcutTab."..id,group.name,function()
            if not tappable(v) or v.mode~="horizontal" or v.category==id then return end
            for _,current in ipairs(v.groups) do
                if current.id==id then
                    readScroll(v)
                    commitScroll(v)
                    selectTab(id)
                    v.returnTicket=nil
                    refresh(v,true)
                    return
                end
            end
        end)
        caption(tab,group.name.."  "..#group.actions,id==v.category)
        v.tabButtons[#v.tabButtons+1] = tab
    end
end

local function layoutChrome(v)
    local width = math.max(1,viewportWidth(v.list))
    local base, gap, modeH, tabH = v.base,6,32,34
    local modeW = math.max(1,math.min(124,math.floor((width-3*gap)/4)))
    caption(v.horizontal,"横向分类",not v.quick and preferredMode=="horizontal")
    caption(v.vertical,"纵向折叠",not v.quick and preferredMode=="vertical")
    caption(v.quickButton,"常用",v.quick)
    caption(v.editButton,v.editing and "完成收藏" or "编辑收藏",v.editing)
    for i,control in ipairs({v.horizontal,v.vertical,v.quickButton,v.editButton}) do
        sizeButton(control.button,control.label,modeW,modeH)
        control.button:SetXY(base.x+(i-1)*(modeW+gap),base.y)
    end
    local count = #v.tabButtons
    local cols = math.min(4,math.max(1,math.floor((width+gap)/120)),math.max(1,count))
    local cell = math.max(1,math.floor((width-(cols-1)*gap)/cols))
    for i,tab in ipairs(v.tabButtons) do
        sizeButton(tab.button,tab.label,cell,tabH)
        tab.button:SetXY(((i-1)%cols)*(cell+gap),math.floor((i-1)/cols)*(tabH+gap))
    end
    local tabRows = math.ceil(count/cols)
    local tabSpace = tabRows*(tabH+gap)
    v.tabs:SetXY(base.x,base.y+modeH+gap)
    v.tabs:SetSize(width,tabSpace)
    v.tabs.visible = count>0
    local top = modeH+gap+tabSpace
    v.list:SetXY(base.x,base.y+top)
    v.list:SetSize(v.list.width,math.max(40,base.height-top))
    if v.border then
        v.border:SetXY(base.borderX,base.borderY+top)
        v.border:SetSize(math.min(width,base.borderW),math.max(40,base.borderH-top))
    end
end

refresh = function(v, first)
    local groups = getGroups(v.adapter)
    if v.quick then
        local rows=quickActions(groups)
        if #rows>0 then groups={{id="quick",name="常用",actions=rows}}
        else v.quick=false end
    end
    local mode=v.quick and "horizontal" or preferredMode
    local category = groups[1] and groups[1].id
    for _,group in ipairs(groups) do if group.id==preferredTab then category=group.id;break end end
    local changed = not sameGroups(v.groups,groups) or mode~=v.mode or category~=v.category or v.wasEditing~=v.editing
    local key = mode=="horizontal" and "Scroll."..(category or "none") or "ScrollY"
    local y = position(key)
    if not first and v.ready and v.scrollKey==key then y=v.list.scrollPane.posY end
    if changed then
        readScroll(v)
        commitScroll(v)
        clearSections(v)
        v.mode,v.category,v.groups,v.wasEditing=mode,category,groups,v.editing
        for _,group in ipairs(groups) do
            if v.mode=="vertical" or group.id==category then
                local section = addSection(v,group)
                for _,action in ipairs(group.actions) do buttonFor(v,section,action) end
            end
        end
        buildTabs(v)
    end
    if changed or first or viewportWidth(v.list)~=v.width then
        layoutChrome(v)
        layout(v)
        if #v.sections>0 then v.list.scrollPane:SetPosY(y,false) end
    end
    v.ready,v.scrollKey,v.lastY = #v.sections>0,key,nil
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
        if v.base then
            list:SetXY(v.base.x,v.base.y)
            list:SetSize(v.base.width,v.base.height)
        end
    end
    if v.border and not v.border.isDisposed then
        v.border:SetXY(v.base.borderX,v.base.borderY)
        v.border:SetSize(v.base.borderW,v.base.borderH)
    end
    for _,obj in pairs({v.backButton,v.horizontal and v.horizontal.button,v.vertical and v.vertical.button,v.quickButton and v.quickButton.button,v.editButton and v.editButton.button,v.tabs}) do
        if not obj.isDisposed then obj:Dispose() end
    end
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
    pinned,recent=history("Pinned"),history("Recent")
    if not preferredMode then preferredMode = preference("Layout",1)==0 and "vertical" or "horizontal" end
    if not preferredTab then
        local prefs = CS.UnityEngine.PlayerPrefs
        preferredTab = prefs and prefs.GetString and prefs.GetString(prefix.."Category","") or ""
    end
    v.border = v.pane:GetChild("list_border")
    v.base = {x=list.x,y=list.y,width=list.width,height=list.height}
    if v.border then
        v.base.borderX,v.base.borderY = v.border.x,v.border.y
        v.base.borderW,v.base.borderH = v.border.width,v.border.height
    end
    -- The frame leaves a fixed band above the scroll viewport. Keep Back in
    -- that band so it stays reachable even at the bottom of a long list.
    local back = control(v.pane,"ACSShortcutBack","返回上级",function()
        if not tappable(v) then return end
        readScroll(v)
        commitScroll(v)
        v.returnTicket = nil
        v.holder:Hide()
    end)
    v.backButton = back.button
    sizeButton(back.button,back.label,108,38)
    back.button:SetXY(list.x,math.max(0,(list.y-38)/2))
    local function setMode(mode)
        if not tappable(v) or (preferredMode==mode and not v.quick) then return end
        v.quick=false
        readScroll(v)
        commitScroll(v)
        v.returnTicket=nil
        preferredMode=mode
        remember("Layout",mode=="horizontal" and 1 or 0)
        refresh(v,true)
    end
    v.horizontal = control(v.pane,"ACSShortcutModeHorizontal","横向分类",function() setMode("horizontal") end)
    v.vertical = control(v.pane,"ACSShortcutModeVertical","纵向折叠",function() setMode("vertical") end)
    v.quickButton=control(v.pane,"ACSShortcutQuick","常用",function()
        if not tappable(v) then return end
        if not v.quick and #quickActions(v.groups)==0 then
            world:ShowMsgBox("点「编辑收藏」，再点功能添加星标。这里也会显示最近用过的功能。","常用")
            return
        end
        v.quick,v.editing=not v.quick,false
        refresh(v,true)
    end)
    v.editButton=control(v.pane,"ACSShortcutEdit","编辑收藏",function()
        if not tappable(v) then return end
        v.quick,v.editing=false,not v.editing
        refresh(v,false)
    end)
    v.tabs = CS.FairyGUI.GComponent()
    v.tabs.name = "ACSShortcutTabs"
    v.pane:AddChild(v.tabs)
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
        if reopened then view.returnTicket,view.editing = nil,false;track(view) end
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
    local ticket,key,y = {},v.scrollKey,v.lastY or 0
    v.returnTicket = ticket
    return function()
        if not running or view ~= v or v.returnTicket ~= ticket or v.window.isDisposed
            or v.holder.window ~= v.window or v.window.contentPane ~= v.pane then return false end
        v.returnTicket = nil
        v.holder:Show()
        if not usable(v) then return false end
        v.showing = true
        refresh(v, true)
        if v.scrollKey==key then v.list.scrollPane:SetPosY(y,false) end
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
