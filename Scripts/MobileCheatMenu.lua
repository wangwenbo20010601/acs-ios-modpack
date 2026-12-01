local menu = GameMain:GetMod("ACSCheatMenu")
local title = "修改器"
local windowKey = "ACS_TouchCheatWindow"
local window, session, pick, revision = nil, nil, nil, 0
local render

local function service(name) return GameMain:GetMod(name, true) end
local function mapNow() return CS.XiaWorld.World.Instance.map end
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
local function chooseTile(s)
    local task={map=s.map, item=s.item, count=s.count, state=s, readyAt=now()+0.30}
    window:Hide()
    session, pick=nil,task
    local ok=pcall(function()
        world:EnterUILuaMode("TableCtrl",{
            Self=task, KC="Walkable|InLight", HeadMsg="点地图上要放置物品的可通行空地",
            Check=function(t,m,k)
                if pick~=t or m~=t.map or m~=mapNow() or not ready(t) then return false end
                return m:KeyVaild(k) and not m:IsInDark(k,true) and not m.Things:GetItemAtGrid(k)
            end,
            Apply=function(t,m,k)
                if pick~=t or m~=t.map or m~=mapNow() or not ready(t) then return end
                pick=nil
                if not m:KeyVaild(k) or m:IsInDark(k,true) or m.Things:GetItemAtGrid(k) then
                    notify("该格已变化，请重新选择空地。")
                    return
                end
                produce(t.state,t.item,t.count,k)
                notify(t.state.note)
            end
        })
    end)
    if not ok then
        pick=nil
        notify("未能打开选格模式，请重新打开修改器并使用默认位置。")
    end
end

render=function()
    local s=session
    if not s or not window then return end
    revision=revision+1
    local actions,lines={},{}
    s.actions=actions
    local function link(label,callback)
        actions[#actions+1]=callback
        return "<a href='"..revision.."_"..#actions.."'><font color='#175968'>"..escape(label).."</font></a>"
    end
    local function row(text) lines[#lines+1]=text end
    local function back(label,page) return link(label,function() go(s,page) end) end
    local function paginate(entries, pageKey, label, selectRow)
        local pages=math.max(1,math.ceil(#entries/s.perPage))
        local pos=math.max(1, math.min(pages,s[pageKey] or 1))
        s[pageKey]=pos
        for i=(pos-1)*s.perPage+1,math.min(pos*s.perPage,#entries) do
            local v=entries[i]
            row(link(label(v),function() selectRow(v) end))
        end
        if pages>1 then
            local parts={}
            if pos>1 then parts[#parts+1]=link("上一页",function() s[pageKey]=pos-1 end) end
            parts[#parts+1]=pos.." / "..pages
            if pos<pages then parts[#parts+1]=link("下一页",function() s[pageKey]=pos+1 end) end
            row(table.concat(parts,"　　 "))
        end
    end
    local function itemList(category,query)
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
        s.rows,s.itemPage,s.heading=rows,1,query and ("搜索 · "..query) or category
        go(s,"items")
    end
    local function search()
        input(s,"输入物品名或物品 ID","",function(q)
            if q~="" then itemList(nil,q) end
        end)
    end
    local heading=title
    if s.page=="home" then
        row(back("添加物品","categories"))
        row(back("人物救治与复活","people"))
    elseif s.page=="categories" then
        heading="添加物品"
        row(link("搜索物品",search))
        paginate(service("ACSCheatItems"):Categories(),"categoryPage",tostring,function(name) itemList(name,nil) end)
        row(back("返回修改器","home"))
    elseif s.page=="items" then
        heading=s.heading
        if #s.rows==0 then row("没有匹配的物品。") end
        paginate(s.rows,"itemPage",function(v) return v.name end,function(v)
            s.item,s.count=v,1
            go(s,"quantity")
        end)
        row(back("返回分类","categories").."　　 "..link("搜索物品",search))
    elseif s.page=="quantity" then
        heading=s.item.name
        row("数量　"..s.count)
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
        row(back("返回物品列表","items"))
    elseif s.page=="itemResult" then
        heading=s.item.name
        row(back("继续添加此物品","quantity").."　　 "..back("选择其他物品","items"))
    elseif s.page=="people" then
        heading="人物救治与复活"
        local rows,reason=service("ACSCheatRevive"):List()
        if #rows==0 then row(escape(reason or "当前地图没有可以救治的弥留人物或可以复活的人物遗体。")) end
        local counts={}
        local function description(v) return v.name.." · "..v.status end
        for _,v in ipairs(rows) do
            local key=description(v)
            counts[key]=(counts[key] or 0)+1
        end
        paginate(rows,"personPage",function(v)
            local label=description(v)
            return counts[label]>1 and (label.." #"..v.id) or label
        end,function(v)
            s.person=v
            s.sameName=counts[description(v)]>1
            go(s,"person")
        end)
        row(link("刷新名单",function() go(s,"people") end).."　　 "..back("返回修改器","home"))
    elseif s.page=="person" then
        local v=s.person
        heading=v.name
        row("当前状态　"..escape(v.status)..(s.sameName and "　编号 "..v.id or ""))
        row(link(v.status=="弥留" and "救治此人" or "复活此人",function()
            if not ready(s) then return end
            local ok,done,msg=pcall(function() return service("ACSCheatRevive"):Apply(v.id,v.status) end)
            s.page="personResult"
            s.note=ok and (msg or (done and "已完成。" or "本次未能完成。")) or "操作中断，请核对人物当前状态。"
        end))
        row(back("返回人物名单","people"))
    elseif s.page=="personResult" then
        heading=s.person.name
        row(back("返回人物名单","people"))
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
    function w:OnShown()
        local root=CS.FairyGUI.GRoot.inst
        local width,height=math.min(root.width-12,620),math.min(root.height-12,440)
        self:SetSize(width,height)
        local pane=self.window.contentPane
        if pane then
            pane:SetSize(width,height,true)
            if pane.m_frame then pane.m_frame:SetSize(width,height) end
            if pane.m_html then pane.m_html:SetXY(16,46); pane.m_html:SetSize(width-32,height-52) end
        end
        self.window:SetXY((root.width-width)/2,(root.height-height)/2)
        if session then session.perPage=math.max(2,math.min(8,math.floor((height-160)/32))) end
        render()
    end
    function w:OnObjectEvent(kind,_,ctx)
        local s=session
        if kind~="onClickLink" or not s or not isCurrent(s) then return end
        local v,i=tostring(ctx.data):match("^(%d+)_(%d+)$")
        if tonumber(v)~=revision then return end
        local fn=s.actions[tonumber(i)]
        if not fn then return end
        -- Invalidate the dispatch before invoking the native mutation.
        revision=revision+1
        local ok=pcall(fn)
        if not ok then s.note="此版本未能执行这项操作，请核对游戏状态。" end
        if isCurrent(s) then render() end
    end
    function w:OnHide() revision=revision+1; session=nil end
    return w
end

function menu:Open(anchor)
    local ok=pcall(function()
        local map=mapNow()
        if not map then notify("请先进入门派地图。"); return end
        local windows=service("Windows")
        local connector=windows and windows:GetWindow("ModListWindow")
        if connector and connector.window and connector.window.isShowing then connector:Hide() end
        window=setupWindow()
        pick=nil
        session={map=map,anchor=anchor,page="home",perPage=4}
        window:Show()
        render()
    end)
    if not ok then notify("未能打开修改器，请确认已进入门派地图。") end
end
local function decorate(_,npc)
    if npc and npc.IsValid and not npc.IsDeath and npc.IsPlayerThing then
        npc:RemoveBtnData(title)
        npc:AddBtnData(title,"res/Sprs/ui/icon_hand","GameMain:GetMod('ACSCheatMenu'):Open(bind)",
            "添加物品，救治或复活本图可处理的人物。",nil)
    end
end
local function register()
    local adapter=service("Jai_HotkeyAdapter")
    if adapter and adapter.register then adapter:register("修改器","打开修改器",function() menu:Open() end) end
end
function menu:OnInit() register() end
function menu:OnEnter()
    register()
    service("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
end
function menu:OnLeave()
    revision=revision+1
    session,pick,window=nil,nil,nil
    service("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
end
