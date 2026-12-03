local menu = GameMain:GetMod("ACSMobileShortcutMenu")
local running, view, nextPoll = false, nil, 0
local pageSize = 8
local groups = {"全部", "农田药田", "房间设置", "狩猎搬运", "地图事件", "其他"}
local mapGroups = {
    ["自动规划农田"]="农田药田", ["自动规划药田"]="农田药田",
    ["规划农田和药田围墙"]="农田药田", ["植物生长倍率"]="农田药田",
    ["房间温控"]="房间设置", ["批量房间温控"]="房间设置", ["房间面积上限"]="房间设置",
    ["一键击杀小动物"]="狩猎搬运", ["自动搬运尸体"]="狩猎搬运",
    ["同图新开"]="地图事件", ["秘宝灵胎概率"]="地图事件", ["春节小妖"]="地图事件"
}

-- Read the adapter's live ordered registry. Its external register API and
-- callbacks continue to belong to the original mod.
local function readRows(v)
    local data = v.adapter.data
    local actions = v.category and data and data:get(v.category)
    local rows, filters = {}, {}
    if not actions then
        v.category, v.filter = nil, "全部"
        if data then
            for name in data:getOrderedPairs() do rows[#rows+1] = name end
        end
    else
        local counts = {}
        for name in actions:getOrderedPairs() do
            local group = mapGroups[name] or "其他"
            counts[group] = true
            if v.category ~= "地图工具" or v.filter == "全部" or group == v.filter then rows[#rows+1] = name end
        end
        if v.category == "地图工具" then
            for _, name in ipairs(groups) do
                if name == "全部" or counts[name] then filters[#filters+1] = name end
            end
            if v.filter ~= "全部" and not counts[v.filter] then
                v.filter, v.page = "全部", 1
                return readRows(v)
            end
        end
    end
    return rows, filters
end

local function labelStyle(text, size)
    local fui = CS.FairyGUI
    text.autoSize = fui.AutoSizeType.Shrink
    text.singleLine = true
    text.align = fui.AlignType.Center
    text.verticalAlign = fui.VertAlignType.Middle
    local fmt = text.textFormat
    fmt.size = size
    text.textFormat = fmt
    text.touchable = false
end

local function control(v, id, size, callback)
    local obj
    if callback then
        obj = assert(UIPackage.CreateObjectFromURL("ui://ncbwb41mv6076"), "缺少原生快捷按钮").asButton
        assert(obj, "快捷按钮类型不匹配")
    else obj = CS.FairyGUI.GTextField() end
    v.owned[#v.owned+1] = obj
    obj.name = "ACSShortcut"..id
    v.pane:AddChild(obj)
    local label = obj
    if callback then
        label = obj:GetTextField()
        assert(label, "快捷按钮缺少文字")
        obj.onClick:Add(function(ctx)
            if ctx then ctx:StopPropagation() end
            if view ~= v or not v.window.isShowing or not obj.visible or not obj.touchable then return end
            local ok, err = pcall(callback)
            if not ok then world:ShowMsgBox(tostring(err), "快捷键连接器") end
        end)
    end
    labelStyle(label, size)
    return {obj=obj, label=label, button=callback ~= nil}
end

local function draw(c, text, x, y, w, h, enabled)
    local obj = c.obj
    if not text then
        if obj.visible then obj.visible = false end
        return
    end
    if not obj.visible then obj.visible = true end
    if c.text ~= text then
        if c.button then obj.title = text else obj.text = text end
        c.text = text
    end
    if obj.x ~= x or obj.y ~= y then obj:SetXY(x,y) end
    if c.w ~= w or c.h ~= h then
        obj:SetSize(w,h)
        if c.button then
            c.label:SetXY(3,0)
            c.label:SetSize(w-6,h)
        end
        c.w,c.h = w,h
    end
    if c.button then
        if obj.grayed ~= (enabled == false) then obj.grayed = enabled == false end
        if obj.touchable ~= (enabled ~= false) then obj.touchable = enabled ~= false end
    end
end

local function refresh(v)
    local rows, filters = readRows(v)
    local list = v.list
    local x,y,w,h = list.x+5,list.y+2,math.floor(list.width)-10,math.floor(list.height)-4
    local gap, navH, filterH = 8, 42, 40
    local pages = math.max(1, math.ceil(#rows/pageSize))
    v.page = math.max(1, math.min(v.page,pages))
    local footer = y+h-navH
    local navW = math.min(112,math.floor(w/4))
    draw(v.back, v.category and "‹  分类" or nil, x,y,navW,navH)
    local heading = v.category or "功能分类"
    local left = v.category and navW+gap or 0
    draw(v.heading, heading.."  ·  "..#rows.." 项", x+left,y,w-left,navH)
    local top = y+navH+gap
    for i,c in ipairs(v.tabs) do
        local f = filters[i]
        c.key = f
        if f then
            local cell = math.floor((w-(#filters-1)*4)/#filters)
            draw(c, (f==v.filter and "✓ " or "")..f,x+(i-1)*(cell+4),top,cell,filterH)
        else draw(c,nil) end
    end
    if #filters > 0 then top = top+filterH+gap end
    local cellW = math.floor((w-gap)/2)
    local cellH = math.floor((footer-top-4*gap)/4)
    for i,c in ipairs(v.tiles) do
        local key = rows[(v.page-1)*pageSize+i]
        c.key = key
        draw(c,key,x+(i-1)%2*(cellW+gap),top+math.floor((i-1)/2)*(cellH+gap),cellW,cellH)
    end
    draw(v.empty, #rows==0 and "暂无已注册功能" or nil, x,top,w,cellH)
    draw(v.prev,"上一页",x,footer,navW,navH,v.page>1)
    draw(v.next,"下一页",x+w-navW,footer,navW,navH,v.page<pages)
    draw(v.index,v.page.." / "..pages,x+navW,footer,w-2*navW,navH)
end

local function attach(v)
    v.heading = control(v,"Heading",24)
    v.empty = control(v,"Empty",20)
    v.index = control(v,"Index",20)
    v.back = control(v,"Back",20,function()
        v.category, v.filter, v.page = nil, "全部", v.homePage
        refresh(v)
    end)
    v.prev = control(v,"Prev",20,function() v.page=v.page-1;refresh(v) end)
    v.next = control(v,"Next",20,function() v.page=v.page+1;refresh(v) end)
    for i=1,#groups do
        local c
        c = control(v,"Filter"..i,19,function()
            if c.key then v.filter,v.page=c.key,1;refresh(v) end
        end)
        v.tabs[i]=c
    end
    for i=1,pageSize do
        local c
        c = control(v,"Tile"..i,22,function()
            if not c.key then return end
            if not v.category then
                v.homePage, v.category, v.filter, v.page = v.page, c.key, "全部", 1
                refresh(v)
            else
                local group = v.adapter.data and v.adapter.data:get(v.category)
                local callback = group and group:get(c.key)
                if callback then callback() else refresh(v) end
            end
        end)
        v.tiles[i]=c
    end
    refresh(v)
    v.list.visible = false
end

local function detach()
    local v = view
    view = nil
    if not v then return end
    if not v.list.isDisposed then v.list.visible = v.wasVisible end
    for _,obj in ipairs(v.owned) do if not obj.isDisposed then obj:Dispose() end end
end
local function poll()
    local windows = GameMain:GetMod("Windows",true)
    local adapter = GameMain:GetMod("Jai_HotkeyAdapter",true)
    local luaWindow = windows and windows.GetWindow and windows:GetWindow("ModListWindow")
    local w = luaWindow and luaWindow.window
    local pane = w and not w.isDisposed and w.contentPane
    if view and (view.window ~= w or view.pane ~= pane) then detach() end
    if not pane or not w.isShowing or not adapter then return end
    if view then refresh(view);return end
    local list = pane:GetChild("list")
    if not list or list.width<200 or list.height<220 then return end
    view = {window=w,pane=pane,list=list,wasVisible=list.visible,adapter=adapter,
        owned={},tabs={},tiles={},filter="全部",page=1,homePage=1}
    attach(view)
end
function menu:OnEnter() running=true;nextPoll=0 end
function menu:OnRender()
    if not running then return end
    local clock = CS and CS.UnityEngine and CS.UnityEngine.Time
    local now = clock and clock.realtimeSinceStartup
    if type(now) ~= "number" or now < nextPoll then return end
    nextPoll = now+0.25
    local ok, err = pcall(poll)
    if not ok then
        pcall(detach)
        nextPoll = now+2
        if self.lastError ~= tostring(err) then
            self.lastError=tostring(err);print("[快捷键连接器] "..self.lastError)
        end
    end
end
function menu:OnLeave() running=false;detach() end
