local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local menu = GameMain:GetMod("ACSCheatMenu")
local title = "修改器"
local windowKey = "ACS_TouchCheatWindow"
local window, session, pick, revision = nil, nil, nil, 0
local render, suspended, placement

local function service(name) return GameMain:GetMod(name, true) end
local function mapNow() local world=CS.XiaWorld.World.Instance;return world and world.map end
local function escape(value)
    return tostring(value or ""):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
end
local function notify(message) world:ShowMsgBox(message,title) end
local function now() return CS.UnityEngine.Time.realtimeSinceStartup end
local function arm(s) s.readyAt=now()+0.30 end
local function ready(s) return not s.readyAt or now()>=s.readyAt end
local function go(s, page)
    s.page, s.note = page, nil
    if page=="quantity" or page=="person" then arm(s) end
end
local function isCurrent(s)
    return session==s and s.map==mapNow()
end

-- Same native text input used by the game's map-seed editor. Browsing and preset
-- quantities remain available on clients that do not expose this overload.
local function input(s, caption, initial, submit)
    local generation = (s.inputGeneration or 0)+1
    s.inputGeneration=generation
    local page=s.page
    local ok=pcall(function()
        CS.Wnd_Message.Show(initial,2,function(value)
            if not isCurrent(s) or s.page~=page or s.inputGeneration~=generation then return end
            s.inputGeneration=generation+1
            if value==nil then return end
            submit(tostring(value):match("^%s*(.-)%s*$"))
            render()
        end,true,caption,1,0,"")
    end)
    if not ok then s.note="当前版本未打开输入框。可按分类浏览，数量可用预设按钮调整。" end
end

local function produce(s, item, count, anchor)
    local ok,done,msg=pcall(function() return service("ACSCheatItems"):Spawn(item.id,count,anchor) end)
    s.note=ok and (msg or (done and "物品已添加。" or "物品未添加。")) or "添加中断，请先核对地图上的物品数量。"
    s.page="itemResult"
end
local function freeTile(map,key)
    if type(key)~="number" then
        local ok,n=pcall(Lib.ToNumber,key)
        if not ok or type(n)~="number" then return nil end
        key=n
    end
    if key<=0 or key~=math.floor(key) then return nil end
    local ok,free=pcall(function()
        return map:KeyVaild(key) and not map:IsInDark(key,true) and not map.Things:GetItemAtGrid(key)
            and map:GirdCanDrop(key,1,nil,false,nil)
    end)
    if ok and free then return key end
end

local function ownsPicker(task)
    return task and task.started and task.logic.pLogicMode and task.mode.tbInfo==task.request
end

local function leavePicker()
    if ownsPicker(pick) then
        pcall(function()
            CS.XiaWorld.UILogicMgr.Instance:ChangeMode(CS.XiaWorld.g_emUILogicMode.Select,nil,false)
        end)
        if ownsPicker(pick) then return false end
    end
    pick=nil
    return true
end

local function clearPlacement()
    local panel=placement
    placement=nil
    if panel and not panel.isDisposed then panel:Dispose() end
end

local function leavePlacement(s,page)
    if not leavePicker() then
        s.note="请点游戏右侧返回箭头退出选点。"
        return false
    end
    go(s,page)
    return true
end

local function isPlacement(s)
    return s.page=="pickTile" or s.page=="tileResult"
end

-- The catalogue is reachable through search, favourites, and several category
-- pages. Keep the actual list the player was reading, including its filter and scroll offset.
local function keepCatalogue(s)
    s.trail[#s.trail+1]={page=s.page,rows=s.rows,heading=s.heading,inStars=s.inStars,
        itemView=s.itemView,categoryView=s.categoryView,goldenView=s.goldenView}
end
local function closeMenu(s)
    if not s or s~=session then return end
    session=nil
    revision=revision+1
    local lists=service("ACSMobileScrollMenu")
    if lists then lists:Close(s) end
    leavePicker()
    clearPlacement()
    if not window.window.isDisposed and window.window.isShowing then window:Hide() end
end

local function backOne(s)
    local page=s.page
    if page=="home" then
        local ret=s.returnTo
        s.returnTo=nil
        closeMenu(s)
        if ret then ret() end
    elseif page=="items" or page=="categories" or page=="golden" then
        local parent=table.remove(s.trail)
        go(s,parent and parent.page or "home")
        if parent then
            s.rows,s.heading,s.inStars=parent.rows,parent.heading,parent.inStars
            s.itemView,s.categoryView,s.goldenView=parent.itemView,parent.categoryView,parent.goldenView
        end
    elseif isPlacement(s) then
        leavePlacement(s,"quantity")
    elseif page=="itemResult" then
        go(s,"quantity")
    elseif page=="worldRows" and s.worldParents then
        s.worldRows,s.worldView,s.worldParents=s.worldParents,s.worldParentView,nil
        go(s,"worldRows")
    elseif page=="worldEdit" and s.worldFlagParent then
        s.worldEntry,s.worldFlagParent=s.worldFlagParent,nil
        go(s,"worldEdit")
    else
        local parent={quantity="items",person="people",personResult="people",
            worldRows="worldSections",worldEdit="worldRows"}
        go(s,parent[page] or "home")
    end
end
local function chooseTile(s)
    pick={map=s.map,item=s.item,count=s.count,state=s}
    go(s,"pickTile")
end

local function enterPicker(task)
    local root=CS.FairyGUI.GRoot.inst
    if root.hasModalWindow or root.hasAnyPopup then return false end
    local logic=service("_LogicMode")
    local mode=logic and logic:GetMode("TableCtrl")
    if not mode or logic.pLogicMode then return false end
    task.logic,task.mode=logic,mode
    task.readyAt=now()+0.30
    task.request={
        Self=task,KC="Walkable|InLight",HeadMsg="点地图上要放置物品的可通行空地",
        Check=function(t,m,k)
            return pick==t and not t.key and m==t.map and isCurrent(t.state)
                and ready(t) and freeTile(m,k)~=nil
        end,
        Apply=function(t,m,k)
            -- The native click returns from Apply before tearing down TableCtrl.
            if pick==t and not t.key and m==t.map and isCurrent(t.state) and ready(t) then
                t.key=freeTile(m,k)
            end
        end
    }
    local ok=pcall(function()
        world:EnterUILuaMode("TableCtrl",task.request)
    end)
    task.started=not not logic.pLogicMode and mode.tbInfo==task.request
    return ok and task.started
end

-- GRoot uses FairyGUI units. Unity reports the iPhone safe area in screen pixels.
local function windowBounds(root,forPlacement)
    local x,y,w,h=0,0,root.width,root.height
    if forPlacement then
        local screen=CS.UnityEngine.Screen
        if screen and screen.width and screen.height and screen.width>0 and screen.height>0 then
            local area=screen.safeArea
            if area and area.width>0 and area.height>0 then
                x=area.x*w/screen.width
                y=(screen.height-area.y-area.height)*h/screen.height
                w,h=area.width*w/screen.width,area.height*h/screen.height
            end
        end
    end
    local width,height=w-12,h-12
    if forPlacement then
        width=math.floor(math.min(234,w*0.43))
        height=128
        return math.floor(x+w-width-12),math.floor(y+math.max(0,(h-height)*0.4)),width,height
    end
    width,height=math.min(width,620),math.min(height,440)
    return math.floor(x+(w-width)/2),math.floor(y+(h-height)/2),math.floor(width),math.floor(height)
end

local function hideForLayout(w,s)
    if not w.window.isShowing then return end
    s.hidingForLayout=true
    w:Hide()
    s.hidingForLayout=nil
end

local function fitWindow(w,s)
    local root=CS.FairyGUI.GRoot.inst
    s.rootWidth,s.rootHeight=root.width,root.height
    local x,y,width,height=windowBounds(root,false)
    if s.width~=width or s.height~=height or s.x~=x or s.y~=y then
        w:SetSize(width,height)
        local pane=w.window.contentPane
        if pane then
            pane:SetSize(width,height,true)
            if pane.m_frame then pane.m_frame:SetSize(width,height) end
            service("ACSScrollableHtml"):Layout(w,16,46,width-32,height-52)
        end
        w.window:SetXY(x,y)
        s.x,s.y,s.width,s.height=x,y,width,height
    end
end

local function showPlacement(s)
    local gui=CS.FairyGUI
    local root=gui.GRoot.inst
    local generation=revision
    local picking=s.page=="pickTile"
    local x,y,width,height=windowBounds(root,true)
    s.rootWidth,s.rootHeight=root.width,root.height
    local ok=pcall(function()
        -- A plain component keeps the game window and map input active while selecting a tile.
        local panel=gui.GComponent()
        placement=panel
        panel.name,panel.opaque="ACSCheatPlacement",false
        panel:SetXY(x,y)
        panel:SetSize(width,height)
        local function label(name,value,top,lineHeight,size)
            local field=gui.GTextField()
            field.name,field.touchable=name,false
            field.autoSize=gui.AutoSizeType.Shrink
            field.align,field.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
            local format=field.textFormat
            format.size,format.color=size,CS.UnityEngine.Color.white
            field.textFormat=format
            field.stroke,field.strokeColor=1,CS.UnityEngine.Color.black
            field:SetXY(0,top)
            field:SetSize(width,lineHeight)
            field.text=value or ""
            panel:AddChild(field)
        end
        label("ACSPlacementTitle",s.item.name.." ×"..s.count,0,25,21)
        label("ACSPlacementStatus",s.note or (picking and "点地图上的空地"),25,27,17)
        local function button(caption,column,row,action)
            local button=gui.UIPackage.CreateObject("InGame","ItemTextOnly_help").asButton
            local buttonWidth=math.floor((width-4)/2)
            panel:AddChild(button)
            button.name,button.title=caption,caption
            button:SetXY(column*(buttonWidth+4),52+row*38)
            button:SetSize(buttonWidth,36)
            local field=button:GetTextField()
            field.autoSize,field.singleLine=gui.AutoSizeType.Shrink,true
            field.align,field.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
            field:SetXY(2,0)
            field:SetSize(buttonWidth-4,36)
            button.onClick:Add(function()
                if placement~=panel or not isCurrent(s) or revision~=generation then return end
                revision=revision+1
                if not pcall(action) then s.note="此版本未能执行这项操作，请核对游戏状态。" end
                if isCurrent(s) then render() end
            end)
        end
        if picking then
            button("取消放置",0,0,function() leavePlacement(s,"quantity") end)
        else
            button("再放一堆",0,0,function() if ready(s) then chooseTile(s) end end)
        end
        button("选择其他物品",1,0,function() leavePlacement(s,"items") end)
        button("返回上级",0,1,function() backOne(s) end)
        button("返回修改器",1,1,function()
            if leavePlacement(s,"home") then s.trail={} end
        end)
        root:AddChild(panel)
    end)
    if not ok then clearPlacement() end
    return ok
end

render=function()
    local s=session
    if not s or not window then return end
    revision=revision+1
    clearPlacement()
    if isPlacement(s) then
        hideForLayout(window,s)
        if pick and not pick.started then return end
        if showPlacement(s) or s.page=="pickTile" then return end
        s.page="itemResult"
    end
    local actions,lines={},{}
    s.actions=actions
    local function token(callback)
        actions[#actions+1]=callback
        return revision.."_"..#actions
    end
    local function link(label,callback)
        return "<a href='"..token(callback).."'><font color='#175968'>"..escape(label).."</font></a>"
    end
    local function row(text) lines[#lines+1]=text end
    local up=link("返回上级",function() backOne(s) end)
    local heading=title
    local function list(entries,key,label,selectRow,commands,empty)
        local lists=service("ACSMobileScrollMenu")
        local generation=revision
        local function active() return isCurrent(s) and generation==revision end
        local function dispatch(callback,q,y)
            if not active() then return end
            s[key]={query=q or "",offset=y or 0}
            revision=revision+1
            local ok=pcall(callback)
            if not ok then s.note="此版本未能执行这项操作，请核对游戏状态。" end
            if isCurrent(s) then render() end
        end
        local rows={}
        for i,v in ipairs(entries) do
            rows[i]={label=label(v),source=v,id=type(v)=="table" and v.id or nil}
        end
        local buttons={}
        for i,command in ipairs(commands or {}) do
            buttons[i]={label=command[1],run=function(q,y) dispatch(command[2],q,y) end}
        end
        local remembered=s[key] or {}
        local spec={title=heading,rows=rows,pause=false,grid=s.page~="people",searchable=s.page~="home",
            query=remembered.query,offset=remembered.offset,notice=s.note or (#rows==0 and empty or nil),
            active=active,actions=buttons,back=function(q,y) dispatch(function() backOne(s) end,q,y) end,
            close=function() if active() then closeMenu(s) end end,
            choose=function(row,q,y) dispatch(function() selectRow(row.source) end,q,y) end}
        if s.page=="items" then
            spec.iconDef=function(row)
                local items=service("ACSCheatItems")
                return items:Definition(row.id)
            end
        end
        s.showingList=true
        if window.window.isShowing then window:Hide() end
        local ok,reason
        if lists then ok,reason=lists:Show(s,spec) end
        if not ok then closeMenu(s);notify(reason or "请更新修改器的滚动菜单组件。") end
    end
    local function openCategory(page)
        keepCatalogue(s)
        go(s,page)
        if page=="categories" then s.categoryView=nil else s.goldenView=nil end
    end
    local function itemList(category)
        if s.page~="items" or s.heading~=(category or "全部物品") then keepCatalogue(s) end
        s.rows=service("ACSCheatItems"):List(category)
        s.itemView=nil
        s.heading,s.inStars=category or "全部物品",category=="星标收藏"
        go(s,"items")
    end
    if s.page=="home" then
        local shortcuts={
            {"添加物品",function() itemList(nil) end},
            {"人物救治与复活",function() go(s,"people") end}
        }
        local function external(label,modName,section)
            local tool=service(modName)
            if tool and tool.Open then
                shortcuts[#shortcuts+1]={label,function()
                    local target=s.anchor
                    suspended=s
                    closeMenu(s)
                    if section then tool:Open(section,target) else tool:Open(target) end
                end}
            end
        end
        external("修改天气","ACSModifierTouch","weather")
        external("人物属性与状态","ACSModifierTouch","npc")
        if service("ACSModifierWorld") then shortcuts[#shortcuts+1]={"门派与世界",function() go(s,"worldSections") end} end
        external("物品、建筑与植物","ACSModifierThings")
        external("江湖人物与堂口","ACSModifierSociety")
        external("制作特殊物品","ACSModifierCreate")
        external("淬体与招募","ACSModifierPractice")
        external("人物转存与成就","ACSModifierExtras")
        external("法宝、镇物与秘宝","ACSModifierRelics")
        return list(shortcuts,"homeView",function(v) return v[1] end,function(v) v[2]() end)
    elseif s.page=="worldSections" then
        heading="门派与世界"
        local editor=service("ACSModifierWorld")
        return list(editor:Sections(),"worldSectionsView",tostring,function(name)
            s.worldRows=editor:Entries(name,s.map,s.anchor)
            s.worldSection,s.worldView=name,nil
            s.worldParents=nil
            go(s,"worldRows")
        end)
    elseif s.page=="worldRows" then
        heading=s.worldSection
        return list(s.worldRows,"worldView",function(v) return v.name end,function(v)
            if v.kind=="group" then
                s.worldParents,s.worldParentView=s.worldRows,s.worldView
                s.worldRows,s.worldView=v.choices(),nil
                return
            end
            s.worldEntry=v
            s.worldFlagParent=nil
            go(s,"worldEdit")
        end,nil,"当前没有可操作的条目。")
    elseif s.page=="worldEdit" then
        local editor=service("ACSModifierWorld")
        local v=s.worldEntry
        heading=v.name
        local previous
        if v.get then
            local ok,value=pcall(v.get)
            if ok then previous=value end
        end
        if previous~=nil then
            row("当前　"..escape(type(previous)=="boolean" and (previous and "开启" or "关闭") or tostring(previous)))
        end
        if v.kind=="action" or v.kind=="toggle" then
            row(link(v.kind=="action" and "确认执行" or (previous and "关闭" or "开启"),function()
                if v.kind=="toggle" and previous==nil then s.note="当前版本无法读取该设置。";return end
                v.set(not previous)
                go(s,"worldRows")
                if not s.worldParents then s.worldRows=editor:Entries(s.worldSection,s.map,s.anchor) end
                s.note=v.name.." · 已执行"
            end))
        else
            row(link("输入数值或名称",function()
                input(s,v.name,previous~=nil and tostring(previous) or "",function(text)
                    local value,msg=editor:Validate(v,text)
                    if value==nil then s.note=msg;return end
                    if v.kind=="flag" then
                        s.worldFlagParent=s.worldEntry
                        s.worldEntry=editor:Flag(value)
                        s.note=nil
                        return
                    end
                    local ok,reason=pcall(v.set,value)
                    s.note=ok and "已提交修改。" or tostring(reason):gsub("^.-:%d+:%s*","")
                end)
            end))
        end
        row(up)
    elseif s.page=="categories" then
        heading="物品分类"
        local categories={"全部物品","星标收藏","结丹专用"}
        for _,category in ipairs(service("ACSCheatItems"):Categories()) do categories[#categories+1]=category end
        return list(categories,"categoryView",tostring,function(name)
            if name=="结丹专用" then openCategory("golden")
            elseif name=="全部物品" then itemList(nil) else itemList(name) end
        end,{{"搜索全部物品",function() itemList(nil) end}})
    elseif s.page=="golden" then
        heading="结丹专用"
        local sections=service("ACSCheatItems"):GoldenSections()
        return list(sections,"goldenView",tostring,function(name) itemList(name) end,{
            {"全部物品",function() itemList(nil) end},{"选择分类",function() openCategory("categories") end}})
    elseif s.page=="items" then
        heading=s.heading
        local items=service("ACSCheatItems")
        local reason
        if s.inStars then s.rows,reason=items:List("星标收藏") end
        return list(s.rows,"itemView",function(v) return items:IsStarred(v.id) and ("★ "..v.name) or v.name end,
            function(v) s.item,s.count=v,1;go(s,"quantity") end,{
                {"选择分类",function() openCategory("categories") end},
                {"星标收藏",function() itemList("星标收藏") end},
                {"结丹专用",function() openCategory("golden") end}
            },reason or (s.inStars and "还没有收藏。选中物品后，点「☆ 加入星标」。" or "没有匹配的物品。"))
    elseif s.page=="quantity" then
        heading=s.item.name
        local items=service("ACSCheatItems")
        row("数量　"..s.count.."　　 "..link(items:IsStarred(s.item.id) and "★ 取消星标" or "☆ 加入星标",function()
            local _,message=items:ToggleStar(s.item.id)
            s.note=message
            arm(s)
        end))
        if s.item.dlc then row(escape("DLC　"..s.item.dlc)) end
        if s.item.hint then row(escape(s.item.hint)) end
        local presets={}
        for _,v in ipairs({1,10,100}) do
            presets[#presets+1]=link(tostring(v),function() s.count=v; s.note=nil; arm(s) end)
        end
        presets[#presets+1]=link("自定数量",function()
            input(s,"输入数量 1–999",tostring(s.count),function(txt)
                local n=txt:match("^%d+$") and tonumber(txt)
                if n and n>=1 and n<=999 then s.count,s.note=n,nil; arm(s) else s.note="请输入 1 至 999 的整数。" end
            end)
        end)
        row(table.concat(presets,"　　 "))
        row(link(s.anchor and "放在弟子附近" or "放在出生点附近",function()
            if ready(s) then produce(s,s.item,s.count,s.anchor) end
        end))
        row(link("点地图放置",function() if ready(s) then chooseTile(s) end end))
        row(up)
    elseif s.page=="itemResult" then
        heading=s.item.name
        row(up.."　　 "..link("选择其他物品",function() go(s,"items") end))
    elseif s.page=="people" then
        heading="人物救治与复活"
        local rows,reason=service("ACSCheatRevive"):List()
        local counts={}
        local function description(v)
            return v.name.." · "..(v.group and v.group.." · " or "")..v.status
        end
        for _,v in ipairs(rows) do
            local key=description(v)
            counts[key]=(counts[key] or 0)+1
        end
        return list(rows,"peopleView",function(v)
            local name=description(v)
            if counts[name]>1 then name=name.." #"..v.id end
            return v.reason and (name.."（受限）") or name
        end,function(v)
            s.person,s.sameName=v,counts[description(v)]>1
            go(s,"person")
        end,{{"刷新名单",function() go(s,"people") end}},
        reason or "当前地图没有可以救治的弥留人物或可以复活的人物遗体。")
    elseif s.page=="person" then
        local v=s.person
        heading=v.name
        row("当前状态　"..escape(v.status)..(v.group and "　"..escape(v.group) or "")..(s.sameName and "　编号 "..v.id or ""))
        if v.reason then row(escape(v.reason))
        else row(link(v.status=="弥留" and "救治此人" or "复活此人",function()
            if not ready(s) then return end
            local ok,done,msg=pcall(function() return service("ACSCheatRevive"):Apply(v.id,v.status,v) end)
            s.page="personResult"
            s.note=ok and (msg or (done and "已完成。" or "本次未能完成。")) or "操作中断，请核对人物当前状态。"
        end)) end
        row(up)
    elseif s.page=="personResult" then
        heading=s.person.name
        row(up)
    end
    if s.note then row(escape(s.note)) end
    if s.showingList then
        service("ACSMobileScrollMenu"):Close(s)
        s.showingList=false
    end
    fitWindow(window,s)
    if not window.window.isShowing then window:Show() end
    window:SetTitle(heading)
    local entity=s.page=="worldEdit" and s.worldEntry.name
        or (s.page=="person" or s.page=="personResult") and s.person.id
        or s.item and s.item.id or ""
    service("ACSScrollableHtml"):Render(window,"<font size='19'>"..table.concat(lines,"<br>").."</font>",
        s,s.page..":"..tostring(entity))
end

local function setupWindow()
    local simple=service("SimpleWindow")
    local w=simple:GetWindow(windowKey)
    if w and (not w.window or w.window.isDisposed) then
        simple.tbWindow[windowKey]=nil
        w=nil
    end
    w=w or simple:CreateWindow(windowKey)
    function w:OnObjectEvent(kind,obj,ctx)
        local s=session
        if not s or not isCurrent(s) then return end
        local key
        if kind=="onClickLink" then key=tostring(ctx.data)
        end
        if not key then return end
        local v,i=key:match("^(%d+)_(%d+)$")
        if tonumber(v)~=revision then return end
        local fn=s.actions[tonumber(i)]
        if not fn then return end
        -- Invalidate the dispatch before invoking the native mutation.
        revision=revision+1
        local ok=pcall(fn)
        if not ok then s.note="此版本未能执行这项操作，请核对游戏状态。" end
        if isCurrent(s) then render() end
    end
    function w:OnHide()
        if session and not session.showingList and not session.hidingForLayout then closeMenu(session) end
    end
    return w
end

local function open(anchor, returnTo, resume)
    local ok=pcall(function()
        local map=mapNow()
        if not map then notify("请先进入门派地图。"); return end
        local windows=service("Windows")
        local connector=windows and windows:GetWindow("ModListWindow")
        if connector and connector.window and connector.window.isShowing then connector:Hide() end
        if session then closeMenu(session) end
        window=setupWindow()
        session=resume or {map=map,anchor=anchor,page="home",trail={},returnTo=returnTo}
        render()
    end)
    if not ok then notify("未能打开修改器，请确认已进入门派地图。") end
end
function menu:Open(anchor, returnTo)
    suspended=nil
    local editor=service("ACSModifierTouch")
    if editor and editor.CloseSession then editor:CloseSession() end
    open(anchor,returnTo)
end
function menu:Resume(anchor)
    local s=suspended
    if not s or s.map~=mapNow() or s.anchor~=anchor then return end
    suspended=nil
    open(anchor,nil,s)
end
local function decorate(_,npc)
    if npc and npc.IsValid and not npc.IsDeath and npc.IsPlayerThing then
        removeAction(npc, title)
        addAction(npc, title,"res/Sprs/ui/icon_hand","GameMain:GetMod('ACSCheatMenu'):Open(bind)",
            "添加物品，救治或复活本图可处理的人物。",nil)
    end
end
local function register()
    local adapter=service("Jai_HotkeyAdapter")
    if adapter and adapter.register then adapter:register("修改器","打开修改器",function()
        local shortcut=service("ACSMobileShortcutMenu")
        menu:Open(nil,shortcut and shortcut.CaptureReturn and shortcut:CaptureReturn())
    end) end
end
function menu:OnInit() register() end
function menu:OnEnter()
    register()
    service("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
end
function menu:OnRender()
    local s=session
    if not s then return end
    if not isCurrent(s) then closeMenu(s);return end
    local task=pick
    if task and not task.started then
        if window.window.isShowing then return end
        if not enterPicker(task) and leavePicker() then
            go(s,"quantity")
            s.note="未能打开地图选格。可结束其他选点操作后重试。"
        end
        render()
    elseif task and (not task.logic.pLogicMode or task.mode.tbInfo~=task.request) then
        leavePicker()
        if task.key and not task.logic.pLogicMode then
            if freeTile(task.map,task.key) then
                produce(s,task.item,task.count,task.key)
            else
                s.note="该格已被占用，请重新选择空地。"
            end
            s.page="tileResult"
            arm(s)
        else
            go(s,"quantity")
        end
        render()
    elseif not s.showingList then
        local root=CS.FairyGUI.GRoot.inst
        if s.rootWidth~=root.width or s.rootHeight~=root.height then render() end
    end
end
function menu:OnLeave()
    if session then closeMenu(session) end
    revision=revision+1
    session,pick,window,suspended=nil,nil,nil,nil
    service("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
end
