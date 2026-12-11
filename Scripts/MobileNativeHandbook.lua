local mod = GameMain:GetMod("ACSNativeHandbook")
local view, nextPoll, active = nil, 0, true
local title = "葵花手册"
local guideRoots

local function make(resource)
    return CS.FairyGUI.UIPackage.CreateObject("InGame", resource)
end

local function dispose(obj)
    if obj and not obj.isDisposed then obj:RemoveFromParent(); obj:Dispose() end
end

local function alive(v)
    return view == v and not v.window.isDisposed and v.window.isShowing and v.window.contentPane == v.pane
        and not v.pane.isDisposed and v.menu.parent == v.pane and v.body.parent == v.pane
        and v.search.parent == v.pane and v.input.parent == v.pane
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
    -- Keep the categories in reach and reserve at least half the native column
    -- for the independently scrollable article list on short landscape layouts.
    local count = v.sections.numChildren
    local columns = count>4 and 2 or 1
    local rows = math.ceil(count/columns)
    local cell = math.min(44, math.max(1, math.floor(menu.height/(2*math.max(1,rows)+1))))
    local width = menu.width/columns
    local band = cell*rows
    v.sections:SetXY(menu.x, menu.y)
    v.sections:SetSize(menu.width, band)
    for i=0,count-1 do
        local item = v.sections:GetChildAt(i)
        item:SetXY(i%columns*width, math.floor(i/columns)*cell)
        item:SetSize(width, cell)
        local button = item:GetChild("n19")
        button:SetSize(width, cell)
        if columns>1 then
            local field = button:GetTextField()
            field.singleLine = false
            field.autoSize = CS.FairyGUI.AutoSizeType.None
            field:SetXY(4,0)
            field:SetSize(math.max(1,width-8),cell)
            local format = field.textFormat
            if format.size and format.size>15 then
                format.size = 15
                field.textFormat = format
            end
        end
    end
    local offset = band + 4
    v.list:SetXY(menu.x, menu.y+offset)
    v.list:SetSize(menu.width, math.max(1, menu.height-offset))
end

local function entryTitle(v)
    if v.mode == "guideSearch" then return "返回手册目录" end
    if v.fromConnector then return "返回连接器" end
    if v.mode then return "返回游戏帮助" end
    return title
end

local function reset(v, mode)
    local list = directory(v)
    if not v.mode then
        v.previous = v.body.text
        v.scroll = v.body.scrollPane.posY
        v.originalField = {width=v.field.width, height=v.field.height,
            autoSize=v.field.autoSize, singleLine=v.field.singleLine}
    elseif v.body.text ~= v.lastText then
        v.previous, v.scroll = v.body.text, v.body.scrollPane.posY
    end
    v.mode = mode
    if GameMain.ACSTrackWindow then
        GameMain.ACSTrackWindow(v.window,function()
            v.returnToMenu = nil
            v.window:HideImmediately()
        end)
    end
    v.revision = v.revision + 1
    align(v)
    list.visible, v.sections.visible, v.menu.visible = true, true, false
    v.entry.title = entryTitle(v)
    while v.sections.numChildren > 0 do v.sections:RemoveChildAt(v.sections.numChildren-1, true) end
    while list.numChildren > 0 do list:RemoveChildAt(list.numChildren-1, true) end
    setPosition(list)
end

local function row(v, list, label, action, indent, location)
    local item = make("HelpMenuItem")
    local btn = item:GetChild("n19")
    local children = item:GetChild("childitem")
    children.visible = false
    list:AddChild(item)
    local height = location and math.max(66, btn.height) or btn.height
    item:SetSize(list.viewWidth or list.width, height)
    if indent then
        btn:SetXY(indent, btn.y)
        btn:SetSize(item.width-indent, height)
    end
    if location then
        local field = btn:GetTextField()
        field.singleLine = false
        field.autoSize = CS.FairyGUI.AutoSizeType.None
        field:SetXY(6,2)
        field:SetSize(math.max(1, btn.width-12), height-4)
        btn.title = label.."\n"..location
    else
        btn.title = label
    end
    local revision = v.revision
    btn.onClick:Add(function()
        if alive(v) and v.mode and revision==v.revision then action() end
    end)
    return btn
end

local function finish(v)
    align(v, true)
    v.list:EnsureBoundsCorrect()
    setPosition(v.list)
end

local function original(v)
    if v.mode then
        if GameMain.ACSUntrackWindow then GameMain.ACSUntrackWindow(v.window) end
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
        v.mode, v.previous, v.lastText, v.guideHistory = nil, nil, nil, nil
    end
    if v.entry and not v.entry.isDisposed then v.entry.title = entryTitle(v) end
end

local function contents()
    local groups = GameMain:GetMod("ACSMobileSunflowerHandbook"):Contents()
    if not guideRoots then
        guideRoots = {}
        for _,group in ipairs(groups) do guideRoots[group.id] = true end
    end
    return groups
end

local function read(v, topic)
    if v.currentRow then v.currentRow.selected = false end
    v.currentRow = v.topicRows[topic]
    v.currentRow.selected = true
    v.guideArticle = topic
    local text = topic.body
    if text ~= topic.label and text:sub(1,#topic.label+1) ~= topic.label.."\n" then
        text = topic.label.."\n\n"..text
    end
    showText(v, text)
end

-- Keep the section shortcuts together above the current set of articles.
-- Selecting an article only touches the right pane, preserving the reader's
-- left-hand scroll position and the buttons underneath their finger.
local function topics(v, section, initial)
    reset(v, "guide")
    v.guideSection = section
    v.currentRow, v.topicRows = nil, {}
    for _,group in ipairs(contents()) do
        local btn = row(v, v.sections, group.label, function() topics(v, group) end)
        btn.selected = group == section
    end
    local items = section.topics
    for _,topic in ipairs(items) do
        v.topicRows[topic] = row(v, v.list, topic.label, function() read(v, topic) end, 10)
    end
    finish(v)
    if initial or items[1] then read(v, initial or items[1]) else showText(v, "没有找到相关篇目。") end
end

local function home(v)
    topics(v, contents()[1])
end

local highlighted = "[color=#A32824]"

-- Match across inline formatting without touching UBB attributes or wiki links.
local function visibleText(text, parts)
    local plain, from, length = {}, 1, 0
    while from <= #text do
        local first, last = text:find("%[/?[%a]+[^%]]*%]", from)
        local htmlFirst, htmlLast = text:find("</?[%a][%w]*[^>]*>", from)
        if htmlFirst and (not first or htmlFirst<first) then first, last = htmlFirst, htmlLast end
        local segment = text:sub(from, first and first-1 or #text)
        plain[#plain+1] = segment
        if parts then
            if segment~="" then
                parts[#parts+1] = {text=segment, first=length+1, last=length+#segment}
            end
            if first then parts[#parts+1] = {tag=text:sub(first,last)} end
        end
        length = length+#segment
        if not last then break end
        from = last+1
    end
    return table.concat(plain)
end

local function mark(text, query)
    local parts = {}
    local plain = visibleText(text, parts):lower()
    local matches, index = {}, 1
    while true do
        local first, last = plain:find(query, index, true)
        if not first then break end
        matches[#matches+1] = {first=first, last=last}
        index = last+1
    end
    local output, nextMatch = {}, 1
    for _,part in ipairs(parts) do
        if part.tag then
            output[#output+1] = part.tag
        else
            local cursor = part.first
            local hit = matches[nextMatch]
            while hit and hit.first <= part.last do
                local first, last = math.max(cursor, hit.first), math.min(part.last, hit.last)
                output[#output+1] = part.text:sub(cursor-part.first+1, first-part.first)
                output[#output+1] = highlighted..part.text:sub(first-part.first+1,last-part.first+1).."[/color]"
                cursor = last+1
                if hit.last > part.last then break end
                nextMatch = nextMatch+1
                hit = matches[nextMatch]
            end
            output[#output+1] = part.text:sub(cursor-part.first+1)
        end
    end
    return table.concat(output)
end

local function snippet(text, first, last)
    local left, right = first, last+1
    for _=1,12 do
        local previous = utf8.offset(text,-1,left)
        if not previous or text:sub(previous,previous)=="\n" then break end
        left = previous
    end
    for _=1,18 do
        if right > #text or text:sub(right,right)=="\n" then break end
        right = utf8.offset(text,2,right) or #text+1
    end
    local before = left>1 and text:sub(left-1,left-1)~="\n" and "…" or ""
    local after = right<=#text and text:sub(right,right)~="\n" and "…" or ""
    return before..text:sub(left,right-1)..after
end

local function addMatch(results, query, id, label, body, source, section)
    local heading = visibleText(label)
    local location = section == "" and source or source.." › "..section
    local plain = visibleText(body)
    local first, last = plain:lower():find(query,1,true)
    local titleMatch = heading:lower():find(query,1,true)
    local locationMatch = section:lower():find(query,1,true)
    if titleMatch or first or locationMatch then
        results[#results+1] = {
            id=id, label=heading, body=body, location=location,
            rowLocation=section=="" and source or section:match(".* › (.+)") or section,
            context=first and snippet(plain, first, last),
            rank=heading:lower()==query and 1 or titleMatch and 2 or first and 3 or 4
        }
    end
end

local function nativeMatches(results, query)
    local logic = CS.XiaWorld.UILogicMgr
    local manager = logic and logic.Instance
    if not manager then return false end
    local seen = {}
    local function visit(parent, section)
        local children = manager:GetHelpChildren(parent)
        local count = children and (Lib and Lib.ToNumber and Lib.ToNumber(children.Count) or tonumber(children.Count)) or 0
        for index=0,count-1 do
            local def = children[index]
            local id = def and def.Name
            if type(id)=="string" and not seen[id] and not id:match("^ACSSunflower_") then
                seen[id] = true
                local label = def.Title or id
                local body = def.Text or ""
                if section~="" or body~="" then addMatch(results,query,id,label,body,"游戏帮助",section) end
                visit(id, section=="" and label or section.." › "..label)
            end
        end
        return count>0
    end
    return visit(nil, "")
end

local function find(query, guideOnly)
    local results, nativeAvailable = {}, false
    if not guideOnly then
        local ok, available = pcall(nativeMatches, results, query)
        nativeAvailable = ok and available
    end
    for _,section in ipairs(contents()) do
        for _,topic in ipairs(section.topics) do
            addMatch(results,query,topic.id,topic.label,topic.body,title,section.label)
        end
    end
    table.sort(results,function(a,b)
        if a.rank~=b.rank then return a.rank<b.rank end
        if a.location~=b.location then return a.location<b.location end
        if a.label~=b.label then return a.label<b.label end
        return a.id<b.id
    end)
    return results, nativeAvailable
end

local function showMatches(v, query, results, guideOnly)
    reset(v, guideOnly and "guideSearch" or "nativeSearch")
    v.currentRow = nil
    local buttons = {}
    local function select(result)
        if v.currentRow then v.currentRow.selected = false end
        v.currentRow = buttons[result]
        v.currentRow.selected = true
        local text = mark(result.location, query).."\n"..mark(result.label,query)
        if result.context then text = text.."\n\n"..mark(result.context,query) end
        local body = result.body
        if body:sub(1,#result.label+1)==result.label.."\n" then body=body:sub(#result.label+2) end
        if body~="" then text = text.."\n\n"..mark(body,query) end
        showText(v,text)
    end
    for _,result in ipairs(results) do
        buttons[result] = row(v,v.list,result.label,function() select(result) end,0,result.rowLocation)
    end
    finish(v)
    if results[1] then select(results[1])
    else showText(v, "没有找到与「"..query.."」相关的篇目。") end
end

local function restoreGuide(v)
    local saved = v.guideHistory
    v.guideHistory = nil
    if saved then
        topics(v,saved.section,saved.article)
        setPosition(v.list,saved.directory)
        setPosition(v.body,saved.body)
    else
        home(v)
    end
end

local function search(v)
    if not alive(v) then return end
    local query = (v.input.title or ""):match("^%s*(.-)%s*$"):lower()
    local guideOnly = v.fromConnector or v.mode=="guide" or v.mode=="guideSearch"
    v.query = query
    if query==title or query=="葵花宝典" or query=="葵花" then
        v.guideHistory = nil
        home(v)
    elseif query=="" then
        if guideOnly then
            if v.mode=="guideSearch" then restoreGuide(v)
            elseif v.mode~="guide" then home(v) end
        else original(v) end
    else
        if v.mode=="guide" then
            v.guideHistory = {section=v.guideSection,article=v.guideArticle,
                directory=v.list.scrollPane.posY,body=v.body.scrollPane.posY}
        end
        local matches, nativeAvailable = find(query, guideOnly)
        if guideOnly or nativeAvailable or #matches>0 then showMatches(v,query,matches,guideOnly)
        else original(v) end
    end
end

-- The XML/native index can already contain the guide sections. Their ordinary
-- root rows are redundant with the fixed entry, but remain useful in native search.
local function syncRoots(v)
    if not guideRoots then contents() end
    local hidden = {}
    for i=0,v.menu.numChildren-1 do
        local item = v.menu:GetChildAt(i)
        local header = item:GetChild("n19")
        local id = header and header.data
        if v.query=="" and guideRoots[id] then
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

local function openReference(v, event)
    if not alive(v) or not v.mode then return end
    local url = event.data
    if type(url)~="string" or url:find("[%s%c<>]") then return end
    if not url:match("^https://wiki%.biligame%.com/acs/[^\\]+$")
        and not url:match("^https://steamcommunity%.com/sharedfiles/filedetails/%?id=%d+$") then return end
    local ok, err = pcall(function() CS.UnityEngine.Application.OpenURL(url) end)
    if ok then event:StopPropagation()
    elseif mod.lastLinkError~=tostring(err) then
        mod.lastLinkError=tostring(err)
        print("[原生帮助手册] "..mod.lastLinkError)
    end
end

local function detach(notify)
    local v = view
    if not v then return end
    if GameMain.ACSUntrackWindow then GameMain.ACSUntrackWindow(v.window) end
    view = nil
    if not v.pane.isDisposed then
        if not v.menu.isDisposed and not v.body.isDisposed then original(v) end
        for item in pairs(v.hidden) do if not item.isDisposed then item.visible = true end end
        if not v.menu.isDisposed then v.menu.foldInvisibleItems = v.originalFold end
        if not v.search.isDisposed then v.search.onClick:Remove(v.onSearch) end
        if v.submit and not v.input.isDisposed then v.submit:Remove(v.onSearch) end
        if v.links and not v.field.isDisposed then v.links:Remove(v.onLink) end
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

local function ensureEntry(v)
    local entry = v.entry
    if entry and not entry.isDisposed and entry.parent==v.pane then
        entry.visible = true
        return
    end
    dispose(entry)
    entry = make("HelpItemBnt")
    v.entry = entry
    entry.name, entry.title = "ACSHandbookEntry", entryTitle(v)
    v.pane:AddChild(entry)
    entry.onClick:Add(function()
        if not alive(v) or v.entry~=entry then return end
        if v.mode=="guideSearch" then
            v.input.title, v.query = "", ""
            restoreGuide(v)
        elseif v.fromConnector then
            v.window:Hide()
            if view==v and not v.window.isShowing then detach(true) end
        elseif v.mode then original(v)
        else home(v) end
    end)
end

local function attach(w, pane)
    local menu, body, button, input = pane:GetChild("menu"), pane:GetChild("Text"), pane:GetChild("search"), pane:GetChild("F")
    if not menu or not body or not button or not input then return end
    local url = pane.resourceURL
    if url and url~="" and url~="ui://0xrxw6g79fbec4" and url~=CS.FairyGUI.UIPackage.GetItemURL("InGame","WindowHelp") then return end
    if not menu.asList or not body.asLabel or not body.scrollPane or not button.asButton or not input.asLabel then return end
    local textField = body:GetChild("title")
    if not textField or not textField.asRichTextField then return end
    local v = {window=w, pane=pane, menu=menu, body=body, search=button, input=input,
        field=textField.asRichTextField, originalFold=menu.foldInvisibleItems, hidden={}, query="", revision=0}
    view = v
    ensureEntry(v)
    v.onSearch = function() search(v) end
    button.onClick:Add(v.onSearch)
    local field = input:GetChild("title")
    v.submit = field and field.asTextInput and field.asTextInput.onSubmit
    if v.submit then v.submit:Add(v.onSearch) end
    v.links = v.field.onClickLink
    v.onLink = function(event) openReference(v, event) end
    if v.links then v.links:Add(v.onLink) end
    v.removed = pane.onRemovedFromStage
    v.onRemove = function() if view==v then detach(true) end end
    if v.removed then v.removed:Add(v.onRemove) end
end

local function attachVisibleHelp()
    local root = CS.FairyGUI.GRoot.inst
    local primary = root:GetTopWindow()
    if not primary then return end
    local function try(window)
        if not window or window.isDisposed then return false end
        -- GRoot also owns controls without the Window contentPane binding.
        local ok, pane = pcall(function()
            if window.isShowing then return window.contentPane end
        end)
        if ok and pane and not pane.isDisposed then attach(window,pane) end
        return view~=nil
    end
    if try(primary) then return end
    for i=root.numChildren-1,0,-1 do
        local child=root:GetChildAt(i)
        if child~=primary and try(child) then return end
    end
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
        attachVisibleHelp()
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
    ensureEntry(view)
    home(view)
    return true
end

local function update()
    collectWindow()
    if view and not alive(view) then detach(true) end
    if not view then attachVisibleHelp() end
    if view then
        ensureEntry(view)
        align(view)
        if view.mode and view.measuredWidth ~= view.body.scrollPane.viewWidth then measure(view) end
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
