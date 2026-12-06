local menu=GameMain:GetMod("ACSAutoWorkMenu")
local title="自动搬运"
local session,pending,entered=0,nil,false
local returnTo,registered
local labels={corpse="尸体",dying="弥留敌人",unconscious="昏迷敌人"}
local function mod(name) return GameMain:GetMod(name,true) end
local function home()
    local game=CS.XiaWorld
    local w=game.World.Instance
    if not w or GameMain:IsLoading() then return end
    if w.GameMode==game.g_emGameMode.Normal or w.GameMode==game.g_emGameMode.HardCore then return w.map end
end
local function number(v) if v~=nil then return type(v)=="number" and v or Lib.ToNumber(v) end end
local function owns(task)
    return task.native and task.logic.pLogicMode==task.native and task.mode.tbInfo==task.request
end
local function clearPending()
    local task=pending
    pending=nil
    if task and owns(task) then
        pcall(function()
            local engine=CS.XiaWorld
            engine.UILogicMgr.Instance:ChangeMode(engine.g_emUILogicMode.Select,nil,false)
        end)
    end
end
local function choose(map,heading,rows,back)
    local token=session
    local scroll=mod("ACSMobileScrollMenu")
    local function active() return entered and token==session and home()==map end
    local function select(run)
        if not active() or not run then return end
        session=session+1
        if scroll then scroll:Close(menu) end
        pending={map=map,run=run}
    end
    if scroll then
        local entries={}
        for _,row in ipairs(rows) do entries[#entries+1]={label=row[1],run=row[2]} end
        local ok,why=scroll:Show(menu,{title=heading,rows=entries,active=active,searchable=#entries>10,
            choose=function(row) select(row.run) end,back=back and function() select(back) end})
        if not ok then world:ShowMsgBox(why or "无法打开自动搬运设置。",title) end
        return
    end
    local names,actions={},{}
    for i,row in ipairs(rows) do names[i],actions[i]=row[1],row[2] end
    if back then names[#names+1],actions[#actions+1]="返回上级",back end
    world:ShowSelectBox(heading,names,1,1,function(list)
        if not list or number(list.Count)~=1 then return end
        local index=number(list[0])
        if index then select(actions[index+1]) end
    end)
end
local function point(map,callback,back)
    local logic=mod("_LogicMode")
    local mode=logic and logic:GetMode("TableCtrl")
    if not mode or logic.pLogicMode then
        world:ShowMsgBox("请先结束当前地图选点。",title)
        return
    end
    local task={map=map,logic=logic,mode=mode,commit=callback,back=back}
    local function check(m,key)
        if pending~=task or not owns(task) or task.key~=nil or not entered or m~=map
            or home()~=map or key==nil then return false end
        return mod("ACSCorpseHaul"):IsDestination(m,key)
    end
    task.request={Self=task,KC="InLight",HeadMsg="点仓库、农田、药田，或一格空地；点返回取消",
        Check=function(_,m,k) return check(m,number(k)) end,
        Apply=function(_,m,k)
            local key=number(k)
            if check(m,key) then task.key=key end
        end}
    pending=task
    local ok,why=pcall(world.EnterUILuaMode,world,"TableCtrl",task.request)
    task.native=logic.pLogicMode
    if not ok or not owns(task) then
        clearPending()
        if not ok then print("[ACSAutoWorkMenu] "..tostring(why)) end
        world:ShowMsgBox("无法打开搬运选点。",title)
    end
end
local function position(site)
    local p=GridMgr:Key2P(site.key)
    local zones={Storage="仓库",Plant="农田",DisciplePlant="药田"}
    return string.format("%s（%d，%d）",zones[site.zone] or "地格",number(p[0]),number(p[1]))
end
local function state(v) return v and "开" or "关" end

local show
local function route(map,kind)
    local haul=mod("ACSCorpseHaul")
    local s=haul:GetSettings(map,kind)
    if not s then return end
    local function finish(ok,reason)
        if ok then route(map,kind) else world:ShowMsgBox(reason,"自动搬运"..labels[kind]) end
    end
    local function back() route(map,kind) end
    local rows={{"在地图上添加地点",function() point(map,function(k) finish(haul:AddSite(map,kind,k)) end,back) end}}
    if #s.sites>0 then
        table.insert(rows,1,{"自动搬运 · "..state(s.enabled),function() finish(haul:SetEnabled(map,not s.enabled,kind)) end})
    end
    if kind=="corpse" then
        rows[#rows+1]={"尸体范围",function()
            local kinds={{"all","全部"},{"human","人类遗体"},{"animal","动物和妖兽尸体"}}
            local options={}
            for _,pair in ipairs(kinds) do
                local id=pair[1]
                options[#options+1]={pair[2]..(id==s.kind and " ✓" or ""),function() finish(haul:SetKind(map,id)) end}
            end
            choose(map,"选择搬运范围",options,back)
        end}
    end
    for i,site in ipairs(s.sites) do
        local index=i
        rows[#rows+1]={string.format("优先 %d · %s",i,position(site)),function()
            choose(map,position(site),{{"设为第一优先",function() finish(haul:EditSite(map,kind,index,true)) end},
                {"移除这个地点",function() finish(haul:EditSite(map,kind,index,false)) end}},back)
        end}
    end
    choose(map,"搬运"..labels[kind]..(#s.sites==0 and " · 待指定地点" or ""),rows,function() show(map) end)
end
show=function(map)
    local haul=mod("ACSCorpseHaul")
    if not haul then world:ShowMsgBox("搬运模块尚未加载。",title);return end
    local rows={}
    for _,id in ipairs({"corpse","dying","unconscious"}) do
        local kind=id
        local settings=haul:GetSettings(map,kind)
        if settings then
            local count=#settings.sites
            local detail=count==0 and "待指定地点" or (state(settings.enabled).." · "..count.." 处地点")
            rows[#rows+1]={"搬运"..labels[kind].." · "..detail,function() route(map,kind) end}
        end
    end
    rows[#rows+1]={"自动屠宰 · "..state(haul:AutoSlaughter()),function() haul:ToggleSlaughter();show(map) end}
    local gear=mod("ACSGearRecovery")
    if gear then
        rows[#rows+1]={"自动捡回装备 · "..state(gear:IsEnabled()),function() gear:Toggle();show(map) end}
    end
    local utilities=mod("ACSAutoUtilities")
    if utilities then
        for _,pair in ipairs({{"ripe","历练灵植成熟提醒"},{"supplies","每日领取势力点物资"},{"cards","淬体自动翻卡"}}) do
            local id=pair[1]
            rows[#rows+1]={pair[2].." · "..state(utilities:IsEnabled(id)),function() utilities:Toggle(id);show(map) end}
        end
    end
    local tending=mod("ACSCorpseCare")
    if tending then
        for _,pair in ipairs({{"search","自动搜身"},{"nurture","尸体蕴养灵植"}}) do
            local id=pair[1]
            rows[#rows+1]={pair[2].." · "..state(tending:IsEnabled(id)),function() tending:Toggle(id);show(map) end}
        end
        rows[#rows+1]={"设置灵植蕴养规则",function() tending:OpenRules() end}
    end
    local execution=mod("ACSInauspiciousExecution")
    if execution and execution.Open then
        rows[#rows+1]={"自动幽珀／劫灰",function() execution:Open(function() show(map) end) end}
    end
    choose(map,title,rows,returnTo)
end
function menu:Open()
    self:OnLoad()
    local shortcut=mod("ACSMobileShortcutMenu")
    returnTo=shortcut and shortcut:CaptureReturn()
    local windows=mod("Windows")
    local picker=windows and windows:GetWindow("ModListWindow")
    if picker and picker.window and picker.window.isShowing then picker:Hide() end
    local map=home()
    if entered and map then pending={map=map,run=function() show(map) end} end
end
local function register()
    local adapter=mod("Jai_HotkeyAdapter")
    if adapter and adapter~=registered and adapter.register then
        adapter:register("地图工具",title,function() menu:Open() end)
        registered=adapter
    end
end
function menu:OnRender()
    if not entered then return end
    if not registered then register() end
    local p=pending
    if not p then return end
    if home()~=p.map then clearPending();return end
    if p.native then
        if owns(p) then return end
        pending=nil
        if p.logic.pLogicMode then return end
        if p.key~=nil then p.commit(p.key) else p.back() end
        return
    end
    local root=CS.FairyGUI and CS.FairyGUI.GRoot.inst
    if root and (root.hasModalWindow or root.hasAnyPopup) then return end
    pending=nil
    p.run()
end
function menu:OnEnter()
    entered=true
    register()
end
function menu:OnLoad()
    session=session+1
    returnTo=nil
    clearPending()
    local scroll=mod("ACSMobileScrollMenu")
    if scroll then scroll:Close(self) end
end
function menu:OnLeave() entered,registered=false,nil;self:OnLoad() end
