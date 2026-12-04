local menu=GameMain:GetMod("ACSAutoWorkMenu")
local session,pending,entered=0,nil,false
local labels={corpse="尸体",dying="弥留敌人",unconscious="昏迷敌人"}
local function mod(name) return GameMain:GetMod(name,true) end
local function home()
    local game=CS.XiaWorld
    local w=game.World.Instance
    if not w or GameMain:IsLoading() then return end
    if w.GameMode==game.g_emGameMode.Normal or w.GameMode==game.g_emGameMode.HardCore then return w.map end
end
local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function choose(map,title,rows)
    local token=session
    local names={}
    for i,row in ipairs(rows) do names[i]=row[1] end
    world:ShowSelectBox(title,names,1,1,function(list)
        if not entered or token~=session or home()~=map or not list or number(list.Count)~=1 then return end
        local row=rows[number(list[0])+1]
        if row then session=session+1;pending={map=map,run=row[2]} end
    end)
end
local function point(map,callback)
    local token=session
    local picker={Self=menu,KC="InLight",HeadMsg="点仓库、农田、药田，或一格空地；点返回取消"}
    picker.Check=function(_,m,k)
        if m~=map or home()~=map or token~=session then return false end
        return mod("ACSCorpseHaul"):IsDestination(m,number(k))
    end
    picker.Apply=function(_,m,k,mode)
        if m==map and home()==map and token==session then
            session=session+1
            local key=number(k)
            pending={map=map,mode=mode,picker=picker,run=function() callback(key) end}
        end
    end
    world:EnterUILuaMode("TableCtrl",picker)
end
local function position(site)
    local p=GridMgr:Key2P(site.key)
    local zones={Storage="仓库",Plant="农田",DisciplePlant="药田"}
    return string.format("%s（%d，%d）",zones[site.zone] or "地格",number(p[0]),number(p[1]))
end
local function state(v) return v and "开" or "关" end

local function route(map,kind)
    local haul=mod("ACSCorpseHaul")
    local s=haul:GetSettings(map,kind)
    if not s then return end
    local function finish(ok,reason)
        if ok then route(map,kind) else world:ShowMsgBox(reason,"自动搬运"..labels[kind]) end
    end
    local rows={{"自动搬运 · "..state(s.enabled),function() finish(haul:SetEnabled(map,not s.enabled,kind)) end},
        {"在地图上添加地点",function() point(map,function(k) finish(haul:AddSite(map,kind,k)) end) end}}
    if kind=="corpse" then
        rows[#rows+1]={"尸体范围",function()
            local kinds={{"all","全部"},{"human","人类遗体"},{"animal","动物和妖兽尸体"}}
            local options={}
            for _,pair in ipairs(kinds) do
                local id=pair[1]
                options[#options+1]={pair[2]..(id==s.kind and " ✓" or ""),function() finish(haul:SetKind(map,id)) end}
            end
            choose(map,"选择搬运范围",options)
        end}
    end
    for i,site in ipairs(s.sites) do
        local index=i
        rows[#rows+1]={string.format("优先 %d · %s",i,position(site)),function()
            choose(map,position(site),{{"设为第一优先",function() finish(haul:EditSite(map,kind,index,true)) end},
                {"移除这个地点",function() finish(haul:EditSite(map,kind,index,false)) end}})
        end}
    end
    choose(map,"自动搬运"..labels[kind],rows)
end
local function show(map)
    local haul=mod("ACSCorpseHaul")
    local rows={}
    for _,id in ipairs({"corpse","dying","unconscious"}) do
        local kind=id
        rows[#rows+1]={"搬运"..labels[kind].." · "..state(haul:GetSettings(map,kind).enabled),function() route(map,kind) end}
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
    choose(map,"自动作业助手",rows)
end
function menu:Open()
    local windows=mod("Windows")
    local picker=windows and windows:GetWindow("ModListWindow")
    if picker and picker.window and picker.window.isShowing then picker:Hide() end
    session=session+1
    local map=home()
    if entered and map then pending={map=map,run=function() show(map) end} end
end
function menu:OnRender()
    local p=pending
    if not p then return end
    if not entered or home()~=p.map or (p.mode and p.mode.tbInfo and p.mode.tbInfo~=p.picker) then pending=nil;return end
    if p.mode and p.mode:GetLogicMode() then return end
    pending=nil
    p.run()
end
function menu:OnEnter()
    entered=true
    local adapter=mod("Jai_HotkeyAdapter")
    if adapter and adapter.register then adapter:register("自动作业助手","全部设置",function() self:Open() end) end
end
function menu:OnLoad() session=session+1;pending=nil end
function menu:OnLeave() entered=false;self:OnLoad() end
