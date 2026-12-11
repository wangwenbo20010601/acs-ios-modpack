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
    if page=="person" then arm(s) end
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
    return task and task.handle and task.logic.pLogicMode==task.handle and task.mode.tbInfo==task.request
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

local function cancelPlacement(s)
    if leavePicker() then return true end
    s.note="请点游戏右侧的返回箭头结束选点。"
    return false
end

local function closeMenu(s)
    if not s or s~=session then return end
    session=nil
    revision=revision+1
    local lists=service("ACSMobileScrollMenu")
    if lists then lists:Close(s) end
    leavePicker()
    pick=nil
    if not window.window.isDisposed and window.window.isShowing then window:Hide() end
end

local function backOne(s)
    local page=s.page
    if page=="home" then
        local ret=s.returnTo
        s.returnTo=nil
        closeMenu(s)
        if ret then ret() end
    elseif page=="items" then
        if cancelPlacement(s) then
            s.categoryPicker=nil
            go(s,"home")
        end
    elseif page=="worldRows" and s.worldParents then
        s.worldRows,s.worldView,s.worldParents=s.worldParents,s.worldParentView,nil
        go(s,"worldRows")
    elseif page=="worldEdit" and s.worldFlagParent then
        s.worldEntry,s.worldFlagParent=s.worldFlagParent,nil
        go(s,"worldEdit")
    else
        local parent={person="people",personResult="people",
            worldRows="worldSections",worldEdit="worldRows"}
        go(s,parent[page] or "home")
    end
end
local function chooseTile(s)
    if not s.item then return end
    if not pick then pick={map=s.map,state=s} end
    arm(pick)
    s.note=nil
end

local function enterPicker(task)
    local root=CS.FairyGUI.GRoot.inst
    if root.hasModalWindow or root.hasAnyPopup then return nil end
    local logic=service("_LogicMode")
    local mode=logic and logic:GetMode("TableCtrl")
    if not mode or logic.pLogicMode then return false end
    task.logic,task.mode=logic,mode
    arm(task)
    task.request={
        Self=task,KC="Walkable|InLight",HeadMsg="点地图上要放置物品的可通行空地",
        Check=function(t,m,k)
            return pick==t and not t.key and m==t.map and isCurrent(t.state)
                and ready(t) and freeTile(m,k)~=nil
        end,
        Apply=function(t,m,k)
            if pick==t and not t.key and m==t.map and isCurrent(t.state) and ready(t) then
                local key=freeTile(m,k)
                if key then
                    -- Capture the choice now. Native TableCtrl exits after Apply returns.
                    t.item,t.count,t.key=t.state.item,t.state.count,key
                end
            end
        end
    }
    local ok=pcall(function() world:EnterUILuaMode("TableCtrl",task.request) end)
    if logic.pLogicMode and mode.tbInfo==task.request then task.handle=logic.pLogicMode end
    return ok and task.handle~=nil
end

local function itemPosition(s,q,y)
    if q~=nil and y~=nil then s.itemViews[s.category or ""]={query=q,offset=y} end
end

local function keepItemPosition(s)
    local lists=service("ACSMobileScrollMenu")
    if lists and lists.Position then
        itemPosition(s,lists:Position(s))
        if s.categoryPicker then
            local q,y=lists:Position(s,true)
            s.categoryPositions[s.categoryPicker]={query=q,offset=y}
        end
    end
end

local function showItemDock(s,generation)
    local items=service("ACSCheatItems")
    local lists=service("ACSMobileScrollMenu")
    local function active() return isCurrent(s) and revision==generation end
    local function dispatch(fn,fromPicker)
        return function(q,y)
            if not active() or pick and pick.key then return end
            if fromPicker then
                s.categoryPositions[s.categoryPicker]={query=q,offset=y}
            else
                itemPosition(s,q,y)
            end
            revision=revision+1
            local ok=pcall(fn)
            if not ok then s.note="未能执行，请核对物品或游戏状态。" end
            if isCurrent(s) then render() end
        end
    end
    local function category(name)
        if not cancelPlacement(s) then return end
        s.category,s.categoryPicker,s.note=name,nil,nil
    end
    local function picker(mode)
        if not cancelPlacement(s) then return end
        s.categoryPicker=s.categoryPicker~=mode and mode or nil
        s.note=nil
    end
    local function action(label,run,enabled)
        return {label=label,run=dispatch(run),enabled=enabled}
    end
    local rows,reason=items:List(s.category)
    local catalogue={}
    for i,item in ipairs(rows) do
        catalogue[i]={id=item.id,label=(items:IsStarred(item.id) and "★ " or "")..item.name,
            item=item,selected=s.item and s.item.id==item.id}
    end
    local remembered=s.itemViews[s.category or ""] or {}
    local selected=s.item
    local note=s.note or reason
    if not note then
        if pick then note="点地图上的可通行空地放置"
        elseif #catalogue==0 then note="这个分类暂时没有物品。"
        elseif not selected then note="点选物品后，可直接在地图上放置。" end
    end
    local panel={
        dock=true,title="添加物品",rows=catalogue,searchable=true,grid=true,pause=false,
        query=remembered.query,offset=remembered.offset,notice=note,active=active,
        actions={action("全部物品",function() category(nil) end),
            action(s.category and s.category~="星标收藏" and s.category or "选择分类",function() picker("categories") end),
            action("星标收藏",function() category("星标收藏") end),
            action("结丹专用",function() picker("golden") end)},
        back=dispatch(function() backOne(s) end),
        close=function() if active() then closeMenu(s) end end,
        choose=function(row,q,y)
            dispatch(function()
                if not s.item or s.item.id~=row.item.id then s.count=1 end
                s.item=row.item
                chooseTile(s)
            end)(q,y)
        end,
        iconDef=function(row) return items:Definition(row.id) end
    }
    if s.categoryPicker then
        local mode=s.categoryPicker
        local choices=mode=="golden" and items:GoldenSections() or items:Categories()
        local pickerRows={}
        for i,name in ipairs(choices) do pickerRows[i]={id=name,label=name,selected=name==s.category} end
        local position=s.categoryPositions[mode] or {}
        panel.picker={title=mode=="golden" and "结丹专用" or "物品分类",searchPrompt="搜索分类",
            rows=pickerRows,query=position.query,offset=position.offset,
            close=dispatch(function() s.categoryPicker=nil end,true),
            choose=function(row,q,y) dispatch(function() category(row.id) end,true)(q,y) end}
    end
    if selected then
        local function count(value)
            s.count,s.note=value,nil
            if pick then arm(pick) end
        end
        local details={}
        if selected.dlc then details[#details+1]="DLC · "..selected.dlc end
        if selected.hint then details[#details+1]=selected.hint end
        panel.footer={title=selected.name.." ×"..s.count,detail=table.concat(details,"　"),groups={
            {action("1",function() count(1) end),action("10",function() count(10) end),action("100",function() count(100) end),
                action("自定数量",function()
                    input(s,"输入数量 1–999",tostring(s.count),function(txt)
                        if s.item~=selected then return end
                        local n=txt:match("^%d+$") and tonumber(txt)
                        if n and n>=1 and n<=999 then count(n) else s.note="请输入 1 至 999 的整数。" end
                    end)
                end)},
            {action(s.anchor and "放在弟子附近" or "放在出生点附近",function()
                if cancelPlacement(s) then produce(s,selected,s.count,s.anchor) end
            end),
                action(pick and "取消选点" or "点地图放置",function()
                    if pick then if cancelPlacement(s) then s.note=nil end else chooseTile(s) end
                end),
                action(items:IsStarred(selected.id) and "★ 取消星标" or "☆ 加入星标",function()
                    local _,message=items:ToggleStar(selected.id)
                    s.note=message
                end)}
        }}
    end
    s.showingList=true
    if window.window.isShowing then window:Hide() end
    local ok,message
    if lists then ok,message=lists:Show(s,panel) end
    if not ok then closeMenu(s);notify(message or "请更新修改器的滚动菜单组件。") end
end

local function fitWindow(w,s)
    local root=CS.FairyGUI.GRoot.inst
    s.rootWidth,s.rootHeight=root.width,root.height
    local width,height=math.min(root.width-12,620),math.min(root.height-12,440)
    local x,y=math.floor((root.width-width)/2),math.floor((root.height-height)/2)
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

render=function()
    local s=session
    if not s or not window then return end
    revision=revision+1
    if s.page=="items" then return showItemDock(s,revision) end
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
        s.showingList=true
        if window.window.isShowing then window:Hide() end
        local ok,reason
        if lists then ok,reason=lists:Show(s,spec) end
        if not ok then closeMenu(s);notify(reason or "请更新修改器的滚动菜单组件。") end
    end
    if s.page=="home" then
        local shortcuts={
            {"添加物品",function() go(s,"items") end},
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
        or ""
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
        if session and not session.showingList then closeMenu(session) end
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
        session=resume or {map=map,anchor=anchor,page="home",itemViews={},categoryPositions={},returnTo=returnTo}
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
    if s.page=="items" then
        local lists=service("ACSMobileScrollMenu")
        if lists and lists.IsOpen and not lists:IsOpen(s) then closeMenu(s);return end
    end
    local task=pick
    if task and not task.handle then
        if window.window.isShowing then return end
        local opened=enterPicker(task)
        if opened==false then
            keepItemPosition(s)
            cancelPlacement(s)
            s.note="未能打开地图选格。请结束其他选点操作后重试。"
            render()
        end
    elseif task and not ownsPicker(task) then
        keepItemPosition(s)
        pick=nil
        if task.key and not task.logic.pLogicMode then
            if freeTile(task.map,task.key) then
                produce(s,task.item,task.count,task.key)
            else
                s.note="该格已被占用，请重新选择空地。"
            end
        else
            s.note="已结束地图选点。"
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
