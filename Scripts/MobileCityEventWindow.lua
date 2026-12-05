local mod=GameMain:GetMod("ACSMobileCityEventWindow")
local cityWindowURL="ui://0xrxw6g7u9cd2ovv3"
local marks={["+"]="＋",["-"]="－",["~"]="±",["="]="",["?"]="？"}
local labels={["+"]="有收益",["-"]="有损失",["~"]="有利有弊",["="]="无变化",["?"]="待核实"}
local active,view,nextPoll
local function helper() return GameMain:GetMod("ACSMobileCityEvents",true) end
local function listMenu() return GameMain:GetMod("ACSMobileScrollMenu",true) end

local function findPanel()
    local w=view and view.window
    if not w or w.isDisposed or not w.isShowing then w=CS.FairyGUI.GRoot.inst:GetTopWindow() end
    local pane=w and w.isShowing and w.contentPane
    if pane and not pane.isDisposed and pane.resourceURL==cityWindowURL then return w,pane end
end

local function clear()
    local old=view
    view=nil
    if not old then return end
    local lists=listMenu()
    if lists then lists:Close(old) end
    for b,title in pairs(old.titles) do
        if not b.isDisposed and b.title==title.written then b.title=title.original end
    end
    if not old.button.isDisposed then old.button:Dispose() end
end

local function eventStillOpen(v)
    if view~=v or v.window.isDisposed or not v.window.isShowing or v.window.contentPane~=v.pane
        or v.controller.selectedIndex~=2 or v.window.curregion~=v.region then return false end
    local core=helper()
    if not core then return false end
    local ok,current=pcall(core.RegionEvent,core,v.region)
    return ok and current and current.policy==v.policy and current.name==v.eventName
end

local function preview(v)
    if not eventStillOpen(v) then return end
    local core,menu=helper(),listMenu()
    if not menu or not core then return end
    local function show(selected)
        if not eventStillOpen(v) then menu:Close(v);return end
        local event=core:RegionEvent(v.region)
        local choices=core:Choices(v.region)
        local rows={}
        for _,row in ipairs(choices) do
            rows[#rows+1]={label=row.label.." · "..(labels[row.status] or "待核实"),source=row}
        end
        local best=core:Best(choices)
        local caption=selected and (selected.label.." · "..(selected.detail or "无法预览"))
            or (best and "优先考虑 "..best.label or "点选一项查看预计后果")
        menu:Show(v,{title=event.title or "势力事件",rows=rows,notice=caption,searchable=false,
            active=function() return eventStillOpen(v) end,
            choose=function(row) show(row.source) end,
            back=function() menu:Close(v) end,close=function() menu:Close(v) end})
    end
    show()
end

local function bind(window,pane,controller,region,event)
    local gui=CS.FairyGUI
    local button=gui.UIPackage.CreateObject("InGame","WndBnt3_Freesize").asButton
    local v={window=window,pane=pane,controller=controller,region=region,policy=event.policy,
        eventName=event.name,button=button,titles={}}
    view=v
    button.name,button.title="ACSCityEventPreview","选项结果"
    button:SetSize(102,23)
    local bg=button:GetChild("n6")
    if bg then bg:SetXY(0,0);bg:SetSize(102,23) end
    pane:AddChild(button)
    button.onClick:Add(function() preview(v) end)
    return v
end

local function sync(now)
    local window,pane=findPanel()
    local controller=pane and pane:GetController("buildtype")
    local buttonList=pane and pane:GetChild("n31")
    if not buttonList or not controller or controller.selectedIndex~=2 or not helper() then clear();return end
    if xlua and xlua.private_accessible and CS.Wnd_QuickCityWindow and not view then
        pcall(xlua.private_accessible,CS.Wnd_QuickCityWindow)
    end
    local region=window.curregion
    local event=region and helper():RegionEvent(region)
    if not event then clear();return end
    local v=view
    if not v or v.window~=window or v.pane~=pane or v.region~=region
        or v.policy~=event.policy or v.eventName~=event.name or v.button.isDisposed then
        clear()
        v=bind(window,pane,controller,region,event)
    end
    local anchor=pane:GetChild("ptip")
    local x=math.floor(buttonList.x+(buttonList.width-v.button.width)/2)
    local y=anchor and anchor.y+anchor.height+2 or buttonList.y+buttonList.height+49
    if v.button.x~=x or v.button.y~=y then v.button:SetXY(x,y) end
    if not v.nextChoices or now>=v.nextChoices then
        v.nextChoices=now+1
        v.choices={}
        for _,row in ipairs(helper():Choices(region)) do v.choices[row.id]=row end
    end
    for i=0,buttonList.numChildren-1 do
        local b=buttonList:GetChildAt(i).asButton
        local ok,id=pcall(Lib.ToNumber,b and b.data)
        local row=ok and v.choices[id]
        if row then
            local title=v.titles[b]
            if not title or b.title~=title.written then title={original=b.title};v.titles[b]=title end
            title.written=row.label..(marks[row.status] or "？")
            if b.title~=title.written then b.title=title.written end
        end
    end
end

function mod:OnEnter() active,nextPoll=true,nil end
function mod:OnLoad() clear();nextPoll=nil end
function mod:OnLeave() active=false;self:OnLoad() end
function mod:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if nextPoll and now<nextPoll and now>=nextPoll-0.25 then return end
    nextPoll=now+0.25
    local ok=pcall(sync,now)
    if not ok then clear() end
end
