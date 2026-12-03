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
local render, suspended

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
    if map:KeyVaild(key) and not map:IsInDark(key,true) and not map.Things:GetItemAtGrid(key) then return key end
end

local function tileMode()
    local logic=service("_LogicMode")
    return logic and logic.pLogicMode and logic:GetMode("TableCtrl")
end
local function leavePicker()
    local task=pick
    pick=nil
    local mode=task and tileMode()
    if mode and mode.tbInfo==task.request then
        CS.XiaWorld.UILogicMgr.Instance:ChangeMode(CS.XiaWorld.g_emUILogicMode.Select,nil,false)
    end
end

-- The catalogue is reachable through search, favourites, and several category
-- pages. Keep the actual list the player was reading, including its page.
local function keepCatalogue(s)
    s.trail[#s.trail+1]={page=s.page,rows=s.rows,heading=s.heading,inStars=s.inStars,
        itemPage=s.itemPage,categoryPage=s.categoryPage,goldenPage=s.goldenPage}
end
local function backOne(s)
    local page=s.page
    if page=="home" then
        local ret=s.returnTo
        s.returnTo=nil
        window:Hide()
        if ret then ret() end
    elseif page=="items" or page=="categories" or page=="golden" then
        local parent=table.remove(s.trail)
        go(s,parent and parent.page or "home")
        if parent then
            s.rows,s.heading,s.inStars=parent.rows,parent.heading,parent.inStars
            s.itemPage,s.categoryPage,s.goldenPage=parent.itemPage,parent.categoryPage,parent.goldenPage
        end
    elseif page=="pickTile" or page=="tileResult" or page=="itemResult" then
        leavePicker()
        go(s,"quantity")
    elseif page=="worldRows" and s.worldParents then
        s.worldRows,s.worldPage,s.worldParents=s.worldParents,s.worldParentPage,nil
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
    local task={map=s.map, item=s.item, count=s.count, state=s, readyAt=now()+0.30}
    pick=task
    go(s,"pickTile")
    local ok=pcall(function()
        task.request={
            Self=task, KC="Walkable|InLight", HeadMsg="点地图上要放置物品的可通行空地",
            Check=function(t,m,k)
                if pick~=t or m~=t.map or m~=mapNow() or not ready(t) then return false end
                return freeTile(m,k)~=nil
            end,
            Apply=function(t,m,k)
                if pick~=t or not isCurrent(s) or m~=t.map or not ready(t) then return end
                pick=nil
                k=freeTile(m,k)
                if not k then
                    s.note="该格已变化，请重新选择空地。"
                else produce(s,t.item,t.count,k) end
                s.page="tileResult"
                arm(s)
                render()
            end
        }
        world:EnterUILuaMode("TableCtrl",task.request)
    end)
    if not ok then
        pick=nil
        go(s,"quantity")
        s.note="未能打开地图选格。可以重选落点或放在出生点附近。"
    end
end

-- GRoot uses FairyGUI units. Unity reports the iPhone safe area in screen pixels.
local function windowBounds(root,browsing,docked)
    local x,y,w,h=0,0,root.width,root.height
    if browsing or docked then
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
    if docked then
        width=math.floor(math.min(295,w*0.48))
        height=math.floor(math.min(228,h-18))
        return math.floor(x+w-width-6),math.floor(y+(h-height)/2),width,height
    end
    if not browsing then width,height=math.min(width,620),math.min(height,440) end
    return math.floor(x+(w-width)/2),math.floor(y+(h-height)/2),math.floor(width),math.floor(height)
end

local function clearGrid(w)
    for _,button in ipairs(w.gridButtons or {}) do button:Dispose() end
    w.gridButtons={}
end

local function fitWindow(w,s,browsing)
    local root=CS.FairyGUI.GRoot.inst
    s.rootWidth,s.rootHeight=root.width,root.height
    local docked=s.page=="pickTile" or s.page=="tileResult"
    if docked and not s.docked then s.originalModal=w.window.modal;w.window.modal=false
    elseif not docked and s.docked then w.window.modal=s.originalModal or false end
    s.docked=docked
    local x,y,width,height=windowBounds(root,browsing,docked)
    if s.width~=width or s.height~=height or s.x~=x or s.y~=y then
        w:SetSize(width,height)
        local pane=w.window.contentPane
        if pane then
            pane:SetSize(width,height,true)
            if pane.m_frame then pane.m_frame:SetSize(width,height) end
            if pane.m_html then pane.m_html:SetXY(16,46); pane.m_html:SetSize(width-32,height-52) end
        end
        w.window:SetXY(x,y)
        s.x,s.y,s.width,s.height=x,y,width,height
        s.perPage=math.max(2,math.min(8,math.floor((height-160)/32)))
    end
end

render=function()
    local s=session
    if not s or not window then return end
    local browsing=s.page=="items" or s.page=="categories" or s.page=="golden" or s.page=="worldRows"
    fitWindow(window,s,browsing)
    clearGrid(window)
    revision=revision+1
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
    local function catalogueLink(label,page)
        return link(label,function() keepCatalogue(s); go(s,page) end)
    end
    local function pageRange(total,pageKey,each)
        local pages=math.max(1,math.ceil(total/each))
        local page=math.max(1,math.min(pages,s[pageKey] or 1))
        s[pageKey]=page
        local controls={}
        if pages>1 then
            if page>1 then controls[#controls+1]=link("上一页",function() s[pageKey]=page-1 end) end
            controls[#controls+1]=page.." / "..pages
            if page<pages then controls[#controls+1]=link("下一页",function() s[pageKey]=page+1 end) end
        end
        return (page-1)*each+1,math.min(page*each,total),table.concat(controls,"　")
    end
    local function grid(entries,pageKey,label,selectRow,nav)
        local gap=6
        local usable=s.width-32
        local columns=math.max(1,math.floor((usable+gap)/162))
        local narrow=s.width<540
        local separatePages=narrow or s.page=="items" and s.width<680
        local top=84+(separatePages and 30 or 0)+(narrow and s.page=="items" and 30 or 0)+(s.note and 30 or 0)
        local available=s.height-top-12
        local rows=math.max(1,math.floor((available+gap)/46))
        local cw=(usable+gap)/columns-gap
        local ch=(available+gap)/rows-gap
        local first,last,controls=pageRange(#entries,pageKey,columns*rows)
        nav=up..(nav~="" and "　"..nav or "")
        if separatePages and controls~="" then row(nav); row(controls)
        else row(nav.."　"..controls) end
        local textRow={}
        for i=first,last do
            local entry=entries[i]
            local caption=label(entry)
            local callback=function() selectRow(entry) end
            local key=token(callback)
            local offset=i-first
            if not window.textGrid then
                local ok,button=pcall(window.AddButton,window,"ACSItemGrid_"..key,caption,
                    16+(offset%columns)*(cw+gap),top+math.floor(offset/columns)*(ch+gap))
                if ok and button then
                    button:SetSize(cw,ch,false)
                    window.gridButtons[#window.gridButtons+1]=button
                else
                    -- Keep browsing available on builds missing the stock button template.
                    window.textGrid=true
                    return false
                end
            else
                textRow[#textRow+1]="<a href='"..key.."'><font color='#175968'>"..escape(caption).."</font></a>"
                if #textRow==columns or i==last then row(table.concat(textRow,"　　 ")); textRow={} end
            end
        end
        return true
    end
    local function itemList(category,query)
        if s.page~="items" or query or s.heading~=(category or "全部物品") then keepCatalogue(s) end
        local rows=service("ACSCheatItems"):List(category)
        if query then
            local needle=query:lower()
            local found={}
            for _,v in ipairs(rows) do
                if tostring(v.name):lower():find(needle,1,true) or tostring(v.id):lower():find(needle,1,true) then
                    found[#found+1]=v
                end
            end
            rows=found
        end
        s.rows,s.itemPage,s.heading=rows,1,query and ("搜索 · "..query) or category or "全部物品"
        s.inStars=category=="星标收藏"
        go(s,"items")
    end
    local function search()
        input(s,"输入物品名或物品 ID","",function(q)
            if q~="" then itemList(nil,q) end
        end)
    end
    local heading=title
    if s.page=="home" then
        local shortcuts={
            {"添加物品",function() itemList(nil,nil) end},
            {"人物救治与复活",function() go(s,"people") end}
        }
        local function external(label,modName,section)
            local tool=service(modName)
            if tool and tool.Open then
                shortcuts[#shortcuts+1]={label,function()
                    local target=s.anchor
                    suspended=s
                    window:Hide()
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
        if not grid(shortcuts,"homePage",function(v)return v[1] end,function(v)v[2]()end,"") then return render() end
    elseif s.page=="worldSections" then
        heading="门派与世界"
        local editor=service("ACSModifierWorld")
        if not grid(editor:Sections(),"worldSectionsPage",tostring,function(name)
            s.worldRows=editor:Entries(name,s.map,s.anchor)
            s.worldSection,s.worldPage=name,1
            s.worldParents=nil
            go(s,"worldRows")
        end,"") then return render() end
    elseif s.page=="worldRows" then
        heading=s.worldSection
        if #s.worldRows==0 then row("当前没有可操作的条目。") end
        if not grid(s.worldRows,"worldPage",function(v) return v.name end,function(v)
            if v.kind=="group" then
                s.worldParents,s.worldParentPage=s.worldRows,s.worldPage
                s.worldRows,s.worldPage=v.choices(),1
                return
            end
            s.worldEntry=v
            s.worldFlagParent=nil
            go(s,"worldEdit")
        end,"") then return render() end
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
        if not grid(categories,"categoryPage",tostring,function(name)
            if name=="结丹专用" then keepCatalogue(s);go(s,"golden")
            elseif name=="全部物品" then itemList(nil,nil) else itemList(name,nil) end
        end,link("搜索物品",search)) then return render() end
    elseif s.page=="golden" then
        heading="结丹专用"
        local sections=service("ACSCheatItems"):GoldenSections()
        if not grid(sections,"goldenPage",tostring,function(name) itemList(name,nil) end,
            link("全部物品",function() itemList(nil,nil) end).."　"..catalogueLink("选择分类","categories")) then return render() end
    elseif s.page=="items" then
        heading=s.heading
        local items=service("ACSCheatItems")
        local readMessage
        if s.inStars then s.rows,readMessage=items:List("星标收藏") end
        local nav=catalogueLink("选择分类","categories").."　"..link("搜索物品",search)
        nav=nav..(s.width<540 and "<br>" or "　")..link("星标收藏",function() itemList("星标收藏",nil) end).."　"..catalogueLink("结丹专用","golden")
        if not grid(s.rows,"itemPage",function(v) return items:IsStarred(v.id) and ("★ "..v.name) or v.name end,function(v)
            s.item,s.count=v,1
            go(s,"quantity")
        end,nav) then return render() end
        if #s.rows==0 then row(readMessage or (s.inStars and "还没有收藏。选中物品后，点「☆ 加入星标」。" or "没有匹配的物品。")) end
    elseif s.page=="quantity" then
        heading=s.item.name
        local items=service("ACSCheatItems")
        row("数量　"..s.count.."　　 "..link(items:IsStarred(s.item.id) and "★ 取消星标" or "☆ 加入星标",function()
            local _,message=items:ToggleStar(s.item.id)
            s.note=message
            arm(s)
        end))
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
    elseif s.page=="pickTile" or s.page=="tileResult" then
        heading=s.item.name.." ×"..s.count
        if s.page=="pickTile" then row("点地图空地放置") else
            row(link("再放一堆",function() if ready(s) then chooseTile(s) end end))
        end
        row(link("选择其他物品",function() leavePicker();go(s,"items") end))
        row(up.."　"..link("返回修改器",function() leavePicker();s.trail={};go(s,"home") end))
    elseif s.page=="itemResult" then
        heading=s.item.name
        row(up.."　　 "..link("选择其他物品",function() go(s,"items") end))
    elseif s.page=="people" then
        heading="人物救治与复活"
        local rows,reason=service("ACSCheatRevive"):List()
        if #rows==0 then row(escape(reason or "当前地图没有可以救治的弥留人物或可以复活的人物遗体。")) end
        local counts={}
        local function description(v)
            return v.name.." · "..(v.group and v.group.." · " or "")..v.status
        end
        for _,v in ipairs(rows) do
            local key=description(v)
            counts[key]=(counts[key] or 0)+1
        end
        local first,last,controls=pageRange(#rows,"personPage",s.perPage)
        for i=first,last do
            local v=rows[i]
            local label=description(v)
            local duplicate=counts[label]>1
            if duplicate then label=label.." #"..v.id end
            if v.reason then label=label.."（受限）" end
            row(link(label,function()
                s.person,s.sameName=v,duplicate
                go(s,"person")
            end))
        end
        if controls~="" then row(controls) end
        row(link("刷新名单",function() go(s,"people") end).."　　 "..up)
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
    window:SetTitle(heading)
    window:SetHtml("<font size='19'>"..table.concat(lines,"<br>").."</font>")
end

local function setupWindow()
    local simple=service("SimpleWindow")
    local w=simple:GetWindow(windowKey)
    if w and (not w.window or w.window.isDisposed) then
        simple.tbWindow[windowKey]=nil
        w=nil
    end
    w=w or simple:CreateWindow(windowKey)
    function w:OnShown() render() end
    function w:OnUpdate()
        local s=session
        if not s then return end
        if pick and s.page=="pickTile" then
            local mode=tileMode()
            if not mode or mode.tbInfo~=pick.request then
                pick=nil
                go(s,"quantity")
                render()
                return
            end
        end
        local root=CS.FairyGUI.GRoot.inst
        if s.rootWidth~=root.width or s.rootHeight~=root.height then
            render()
        end
    end
    function w:OnObjectEvent(kind,obj,ctx)
        local s=session
        if not s or not isCurrent(s) then return end
        local key
        if kind=="onClickLink" then key=tostring(ctx.data)
        elseif kind=="onClick" and obj then key=tostring(obj.name):match("^ACSItemGrid_(%d+_%d+)$") end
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
        leavePicker()
        if session and session.docked then self.window.modal=session.originalModal or false end
        revision=revision+1;session=nil;clearGrid(self)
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
        window=setupWindow()
        leavePicker()
        if session and session.docked then window.window.modal=session.originalModal or false end
        session=resume or {map=map,anchor=anchor,page="home",perPage=4,trail={},returnTo=returnTo}
        session.actions=nil
        window:Show()
        if not session.actions then render() end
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
function menu:OnLeave()
    if window and window.window and not window.window.isDisposed then clearGrid(window) end
    revision=revision+1
    session,pick,window,suspended=nil,nil,nil,nil
    service("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
end
