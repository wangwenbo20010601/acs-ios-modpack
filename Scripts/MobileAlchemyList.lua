local lists = GameMain:GetMod("ACSAlchemyList")
local current

local function dispose(view)
    if not view then return end
    if current == view then current = nil end
    if view.window and GameMain.ACSUntrackWindow then GameMain.ACSUntrackWindow(view.window) end
    if view.clock then
        local clock = view.clock
        view.clock = nil
        clock:Play(0,true)
    end
    if view.window and not view.window.isDisposed then
        if view.window.isShowing then view.window:Hide() end
        view.window:Dispose()
    end
end

local function texture(def)
    local ok, path = pcall(function() return def:GetTexPath(0) end)
    if ok and type(path) == "string" and path ~= "" then return path end
    if type(def.TexPath) == "string" then
        local first = def.TexPath:match("^%s*([^;]+)")
        if first then return first:gsub("\\", "/"):match("^%s*(.-)%s*$") end
    end
end

local function paintIcon(view, cell, def)
    local icon = cell:GetChild("ACSAlchemyIcon")
    if icon then icon.visible = false end
    local path
    if def then
        if view.textures[def] == nil then view.textures[def] = texture(def) or false end
        path = view.textures[def]
    end
    if not path then
        if icon then icon.url = nil end
        return false
    end
    if not icon then
        local gui = CS.FairyGUI
        icon = gui.UIObjectFactory.NewObject(gui.ObjectType.Loader).asLoader
        icon.name, icon.touchable, icon.visible = "ACSAlchemyIcon", false, false
        icon.fill = gui.FillType.Scale
        cell:AddChild(icon)
    end
    icon.url = path
    icon.color = def.Color or CS.UnityEngine.Color.white
    icon:SetXY(8, 4)
    icon:SetSize(42, 42)
    icon.visible = true
    return true
end

local function fill(view, offset)
    local page, list, gui = view.page, view.list, CS.FairyGUI
    page.matches = {}
    local query = view.search.text or ""
    local needle = query:lower()
    list:RemoveChildrenToPool()
    local width = math.max(64, math.min(list.width, list.viewWidth))
    for _, entry in ipairs(page.entries) do
        if needle == "" or entry.label:lower():find(needle, 1, true) or
                tostring(entry.id or ""):lower():find(needle, 1, true) then
            page.matches[#page.matches + 1] = entry
            local cell = list:AddItemFromPool().asButton
            cell:SetSize(width, 50)
            cell.title = entry.label
            -- A missing sprite or unavailable loader affects only this row's artwork.
            local ok, painted = pcall(paintIcon,view,cell,entry.iconDef)
            local left = ok and painted and 58 or 12
            local title = cell:GetTextField()
            title.singleLine, title.autoSize = true, gui.AutoSizeType.Shrink
            title.align, title.verticalAlign = gui.AlignType.Left, gui.VertAlignType.Middle
            title:SetXY(left, 0)
            title:SetSize(math.max(1,width-left-8), 50)
        end
    end
    view.empty.visible = #page.matches == 0
    list:EnsureBoundsCorrect()
    list.scrollPane:SetPosY(offset or 0, false)
end

local function layout(view)
    local root = CS.FairyGUI.GRoot.inst
    local width = math.min(780, math.max(150, root.width - 100))
    local height = math.min(610, math.max(155, root.height - 90))
    local pane = view.window.contentPane
    view.window:SetSize(width,height)
    pane:SetSize(width,height)
    view.frame:SetXY(0,0)
    view.frame:SetSize(width,height)
    view.heading:SetXY(18,55)
    view.heading:SetSize(width-36,48)
    view.searchBar:SetXY(105,109)
    view.searchBar:SetSize(math.max(40,width-133),32)
    view.search:SetSize(math.max(10,view.searchBar.width-16),30)
    view.back:SetXY(22,109)
    view.back:SetSize(77,32)
    local listY = 150
    view.background:SetXY(15,listY-4)
    view.background:SetSize(width-30,math.max(24,height-listY-10))
    view.list:SetXY(22,listY)
    view.list:SetSize(width-44,math.max(20,height-listY-17))
    view.empty:SetXY(25,listY)
    view.empty:SetSize(width-50,45)
    view.window:SetXY(math.floor((root.width-width)/2),math.floor((root.height-height)/2))
    view.rootW, view.rootH = root.width, root.height
end

local function build(view)
    local gui = CS.FairyGUI
    local win = gui.Window()
    view.window = win
    if GameMain.ACSTrackWindow then GameMain.ACSTrackWindow(win,function() dispose(view) end) end
    local pane = assert(gui.UIPackage.CreateObject("InGame","WindowSelectCommon").asCom)
    win.contentPane, win.modal = pane, true
    for i=0,pane.numChildren-1 do
        local child = pane:GetChildAt(i)
        local keep = child.name=="frame" or child.name=="n25" or child.name=="n30" or child.name=="n34"
        -- n40 controls the stock selector. Our frame, header, background and
        -- scroll list must remain visible when the selector hides its group.
        if keep then child.group=nil end
        child.visible = keep
    end
    view.frame = pane:GetChild("frame").asCom
    view.frame:GetChild("title").text = "天工录"
    view.heading = pane:GetChild("n34").asTextField
    view.heading.singleLine = false
    view.heading.autoSize = gui.AutoSizeType.Shrink
    view.heading.align, view.heading.verticalAlign = gui.AlignType.Center, gui.VertAlignType.Middle
    view.background, view.list = pane:GetChild("n30"), pane:GetChild("n25").asList
    -- The retail n25 has an authored ScrollPane. Use stock text buttons as
    -- full-width rows and the game's loader factory for its local sprites.
    assert(view.list.scrollPane,"天工录缺少滚动区域")
    view.list.layout, view.list.autoResizeItem = gui.ListLayoutType.SingleColumn, false
    view.list.lineGap = 3
    view.list.defaultItem = assert(gui.UIPackage.GetItemURL("InGame","ItemTextOnly_help"))
    view.back = gui.UIPackage.CreateObject("InGame","WndBnt3").asButton
    view.back.title = "返回"
    pane:AddChild(view.back)
    view.searchBar = gui.UIPackage.CreateObject("InGame","InputTextField").asCom
    pane:AddChild(view.searchBar)
    local random = view.searchBar:GetChild("n2")
    if random then random.visible = false end
    view.search = view.searchBar:GetChild("title").asTextInput
    view.search.promptText = "搜索名称或编号"
    view.empty = gui.GTextField()
    view.empty.text, view.empty.touchable, view.empty.align = "没有匹配的条目", false, gui.AlignType.Center
    local format = view.empty.textFormat
    format.color, format.size = CS.UnityEngine.Color.black, 18
    view.empty.textFormat = format
    pane:AddChild(view.empty)
    local function active() return current == view and view.base.active() end
    local function invoke(fn)
        if not active() then return end
        local ok, err = pcall(fn)
        if not ok then world:ShowMsgBox(tostring(err), "天工录") end
    end
    view.search.onChanged:Add(function()
        if active() and view.page and not view.changing then fill(view,0) end
    end)
    view.list.onClickItem:Add(function(ctx)
        if not active() or not view.page then return end
        local index = view.list:GetChildIndex(ctx.data)
        local entry = view.page.matches[index+1]
        if entry then invoke(function() view.page.choose(entry) end) end
    end)
    view.back.onClick:Add(function() if view.page then invoke(view.page.back) end end)
    local close = view.frame:GetChild("n5") or view.frame:GetChild("closeButton")
    if close then close.onClick:Add(function() invoke(view.leave) end) end
    layout(view)
end

function lists:Close()
    dispose(current)
end

function lists:Session(base, leave)
    self:Close()
    local view = {base=base, leave=leave, pickMemory={}, textures={}}
    local ok,err = pcall(build,view)
    if not ok then
        dispose(view)
        print("[天工录] 滚动列表未能创建："..tostring(err))
        return base
    end
    current = view
    local function show(page,query,offset)
        if view.page and view.page.pickKey then
            view.pickMemory[view.page.pickKey]={view.search.text,view.list.scrollPane.posY}
        end
        view.page = page
        view.changing = true
        view.search.text = query or ""
        view.changing = false
        view.heading.text = page.title
        if not view.window.isShowing then view.window:Show() end
        fill(view, offset)
        if not view.clock then
            local clock=CS.XiaWorld.MainManager.Instance
            clock:Pause(true)
            view.clock=clock
        end
    end
    local function browse(title, entries, choose, back, query, offset)
        local function tap(entry)
            local q,y = view.search.text, view.list.scrollPane.posY
            local function again() browse(title,entries,choose,back,q,y) end
            choose(entry,q,y,again)
        end
        show({title=title,entries=entries,choose=tap,back=back},query,offset)
    end
    local function pick(title, actions)
        local entries,back={},leave
        for i,row in ipairs(actions) do
            if i == #actions and row[1]:match("^返回") then
                back = row[2]
            else
                entries[#entries+1] = {label=row[1],iconDef=row.iconDef,run=row[2]}
            end
        end
        -- A notice can change the heading after a queue or favorite action.
        local key=title:match("^[^\n]+") or title
        local at=view.pickMemory[key] or {}
        if view.page and view.page.pickKey==key then at={view.search.text,view.list.scrollPane.posY} end
        show({title=title,entries=entries,choose=function(e) e.run() end,back=back,pickKey=key},at[1],at[2])
    end
    return {map=base.map, active=base.active, input=base.input, pick=pick, browse=browse}
end

function lists:OnRender()
    local view=current
    if not view then return end
    if not view.base.active() or view.window.isDisposed or (view.page and not view.window.isShowing) then
        dispose(view)
        return
    end
    local root=CS.FairyGUI.GRoot.inst
    if view.rootW ~= root.width or view.rootH ~= root.height then
        local y=view.list.scrollPane.posY
        layout(view)
        if view.page then fill(view,y) end
    end
end

function lists:OnLeave() self:Close() end
