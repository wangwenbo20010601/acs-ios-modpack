local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local ui = GameMain:GetMod("ACSCorpseHaulUI")
local title = "自动搬运尸体"
local kinds = {{"all","全部尸体"}, {"human","仅人类遗体"}, {"animal","仅动物和妖兽尸体"}}
local session, pending, entered, registered = 0, nil, false, false

local function number(v)
    if type(v)=="number" then return v end
    if v~=nil then
        local ok,n=pcall(Lib.ToNumber,v)
        if ok and type(n)=="number" then return n end
    end
end

local function homeMap()
    local engine=CS.XiaWorld
    local w=engine.World.Instance
    if not w or GameMain:IsLoading() then return nil end
    if w.GameMode==engine.g_emGameMode.Normal or w.GameMode==engine.g_emGameMode.HardCore then return w.map end
end

local function current(id,map)
    return entered and session==id and homeMap()==map
end

local function defer(id,map,action,mode,request)
    pending=function()
        if not current(id,map) then return end
        if mode then
            if mode.tbInfo and mode.tbInfo~=request then return end
            if mode:GetLogicMode() then return false end
        end
        action()
    end
end

local function choose(id,map,caption,options,selected)
    local handled=false
    world:ShowSelectBox(caption,options,1,1,function(rows)
        if handled or not current(id,map) then return end
        handled=true
        if not rows or number(rows.Count)~=1 then return end
        local index=number(rows[0])
        if index and options[index+1] then defer(id,map,function() selected(index+1) end) end
    end)
end

local settingsMenu

local function setDestination(id,map,haul)
    local used=false
    local request={Self=ui,KC="InLight",HeadMsg="点一格可放置尸体的地面；点返回取消"}
    request.Check=function(_,m,k)
        local key=number(k)
        if used or not current(id,map) or m~=map or key==nil then return false end
        return haul:IsDestination(map,key)
    end
    request.Apply=function(_,m,k,mode)
        local key=number(k)
        if used or not current(id,map) or m~=map or key==nil then return end
        used=true
        defer(id,map,function()
            local ok,reason=haul:SetDestination(map,key)
            if ok then settingsMenu(id,map,haul)
            else world:ShowMsgBox(reason or "这格不能存放尸体，请重新选点。",title) end
        end,mode,request)
    end
    world:EnterUILuaMode("TableCtrl",request)
end

local function update(id,map,haul,ok,reason)
    if ok then settingsMenu(id,map,haul)
    else world:ShowMsgBox(reason or "设置未生效，请重新打开自动搬运。",title) end
end

settingsMenu=function(id,map,haul)
    local s=haul:GetSettings(map)
    if not s then world:ShowMsgBox("请先进入门派主地图。",title); return end
    local range
    for _,kind in ipairs(kinds) do if kind[1]==s.kind then range=kind[2] end end
    local options={s.key~=nil and "更改搬运地点" or "在地图上指定搬运地点","搬运范围 · "..(range or "全部尸体")}
    local caption=title.." · 待指定地点"
    if s.key~=nil then
        local pos=GridMgr:Key2P(s.key)
        caption=string.format("%s · %s（%d，%d）",title,s.enabled and "已开启" or "已暂停",number(pos[0]),number(pos[1]))
        options[3]=s.enabled and "暂停自动搬运" or "恢复自动搬运"
    end
    choose(id,map,caption,options,function(index)
        if index==1 then setDestination(id,map,haul)
        elseif index==2 then
            local labels={}
            for i,k in ipairs(kinds) do labels[i]=k[2] end
            choose(id,map,"选择要搬运的尸体",labels,function(i)
                update(id,map,haul,haul:SetKind(map,kinds[i][1]))
            end)
        elseif index==3 then update(id,map,haul,haul:SetEnabled(map,not s.enabled)) end
    end)
end

function ui:Open()
    session=session+1
    pending=nil
    local windows=GameMain:GetMod("Windows",true)
    local menu=windows and windows:GetWindow("ModListWindow")
    if menu and menu.window and menu.window.isShowing then menu:Hide() end
    local map=homeMap()
    if not entered or not map then world:ShowMsgBox("请先进入门派主地图。",title); return end
    local id,haul=session,GameMain:GetMod("ACSCorpseHaul",true)
    if not haul or type(haul.GetSettings)~="function" then world:ShowMsgBox("尸体搬运模块尚未加载。",title); return end
    defer(id,map,function() settingsMenu(id,map,haul) end)
end

local function menuEntry()
    local menu=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if menu and menu.register then
        menu:register("地图工具",title,function() ui:Open() end)
        registered=true
    end
end

local function decorate(_,n)
    if not n or not n.IsValid then return end
    removeAction(n, title)
    if n.map==homeMap() and n.Camp==g_emFightCamp.Player and n.IsSmartRace and not n.IsDeath then
        addAction(n, title,"res/Sprs/ui/icon_hand","GameMain:GetMod('ACSCorpseHaulUI'):Open()",
            "在地图上指定尸体集中地点，设置搬运范围或暂停。",nil)
    end
end

function ui:OnEnter()
    entered=true
    menuEntry()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc,decorate,self)
end

function ui:OnRender()
    if not entered then return end
    if not registered then menuEntry() end
    if pending then
        local action=pending
        pending=nil
        if action()==false then pending=action end
    end
end

function ui:OnLoad()
    session=session+1
    pending=nil
end

function ui:OnLeave()
    self:OnLoad()
    entered,registered=false,false
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc,self)
end
