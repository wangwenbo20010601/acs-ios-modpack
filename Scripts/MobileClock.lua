local clock = GameMain:GetMod("MobileClock")
local rates = {1, 5, 10, 15, 20, 25, 40, 60}
local extras = {15,25}
local view, custom, resumeRate, nextCheck
local function game() return CS.XiaWorld.MainManager.Instance end

-- On the mobile InGame package this button draws × as an image. Its
-- "Other" controller page displays that image and the ordinary numeric title.
local function other(button,rate)
    local c=button:GetController("Speed")
    if c.selectedPage~="Other" then c.selectedPage="Other" end
    local text=tostring(rate)
    if button.title~=text then button.title=text end
end

local function setRate(rate, preservePause)
    local g=game()
    if not g then error("请先进入门派地图。") end
    if rate==0 then
        g:Pause(false)
        if g.Runing then error("游戏仍在运行。") end
        return
    end
    if (g.syspause or 0)>0 or (preservePause and not g.Runing) then g:ChangeSpeed(rate)
    else g:Play(rate,false) end
    if g.gamespeed~=rate then error("游戏当前仍为 "..tostring(g.gamespeed).." 倍。") end
    local previous=custom
    custom=rate>5 and rate or nil
    if not view then return end
    if custom then other(view.button,custom)
    elseif previous then
        local c=view.button:GetController("Speed")
        local page=tostring(rate)
        if c:HasPage(page) then c.selectedPage=page end
    end
end

function clock:SetRate(rate,preservePause)
    local ok,err=pcall(setRate,rate,preservePause)
    if not ok then world:ShowMsgBox(tostring(err),"触屏调速") end
    return ok
end

local function attachMenu(self)
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if not adapter or not adapter.register or self.menu==adapter then return end
    local function choose(rate)
        local windows=GameMain:GetMod("Windows",true)
        local pane=windows and windows:GetWindow("ModListWindow")
        if pane and pane.window and pane.window.isShowing then pane:Hide() end
        self:SetRate(rate)
    end
    adapter:register("触屏调速","暂停",function() choose(0) end)
    for _,rate in ipairs(rates) do
        adapter:register("触屏调速",rate.." 倍速",function() choose(rate) end)
    end
    self.menu=adapter
end

local function sizeList(v,height)
    local list=v.list
    local bottom=list.y+list.height
    if list.height~=height then list:SetSize(list.width,height) end
    if list.y~=bottom-height then list:SetXY(list.x,bottom-height) end
end

local function leaveView()
    local v=view
    view,resumeRate=nil,nil
    if not v then return end
    if not v.pause.isDisposed then v.pause.onClick:RemoveCapture(v.onPause) end
    if not v.list.isDisposed then v.list.onClickItem:RemoveCapture(v.onNative) end
    for _,r in pairs(v.rows) do
        if not r.button.isDisposed then
            r.button.onClick:RemoveCapture(r.click)
            if r.button.parent==v.list and r.button.name==r.name then r.button:Dispose() end
        end
    end
    if not v.list.isDisposed and v.list.height==v.height then sizeList(v,v.baseHeight) end
end

local function createRow(v,rate)
    local list=v.list
    -- Use a fresh instance: the game's list may recycle its native rows.
    local row=UIPackage.CreateObjectFromURL(list.defaultItem).asButton
    local name=tostring(rate)
    row.name=name
    local entry={button=row,name=name}
    entry.click=function(event)
        if view~=v or row.parent~=list or row.name~=name or not list.visible then return end
        -- Physical taps bubble via FairyGUI.Stage. Capture stops both the
        -- target's stock callback and GList's onClickItem index dispatcher.
        event:StopPropagation()
        v.button.onClick:Call()
        if list.visible then list.visible=false end
        -- A stock close callback may refresh the last native selection.
        -- Commit the requested speed after that refresh has completed.
        clock:SetRate(rate,true)
    end
    row.onClick:AddCapture(entry.click)
    list:AddChild(row)
    other(row,rate)
    return entry
end

local function parts(group)
    local panel=group and group.asCom
    if not panel then return end
    local b,p,l=panel:GetChild("speedBtn"),panel:GetChild("goStopBtn"),panel:GetChild("speedBtnList")
    b,p,l=b and b.asButton,p and p.asButton,l and l.asList
    local speed=b and b:GetController("Speed")
    if p and l and speed and speed:HasPage("Other") and l.defaultItem and l.defaultItem~="" then
        return b,p,l
    end
end

local function panelParts(ui)
    -- WindowGameMain.n151 is GameSpeedBtns in the retail mobile package.
    -- If a newer layout renames this instance, recognize the same authored
    -- component asset and its three children, independent of screen position.
    local b,p,l=parts(ui:GetChild("n151"))
    if b then return b,p,l end
    for i=0,ui.numChildren-1 do
        local child=ui:GetChildAt(i)
        if child.resourceURL=="ui://0xrxw6g7ofwyljryq9" then return parts(child) end
    end
end

local function syncHud()
    local g=game()
    local main=CS.Wnd_GameMain.Instance
    local ui=main and main.UIInfo
    local b,p,l
    if ui and not ui.isDisposed then b,p,l=panelParts(ui) end
    if view and (view.button~=b or view.pause~=p or view.list~=l) then leaveView() end
    if not b or not g then return end
    if not view then
        local v={button=b,pause=p,list=l,rows={},baseHeight=l.height}
        view=v
        v.onNative=function(e)
            if e.data then custom,resumeRate=nil,nil end
        end
        v.onPause=function()
            resumeRate=not game().Runing and custom or nil
        end
        l.onClickItem:AddCapture(v.onNative)
        p.onClick:AddCapture(v.onPause)
    end
    local v=view
    if resumeRate then
        local chosen=resumeRate
        resumeRate=nil
        if g.Runing and custom==chosen and g.gamespeed~=chosen then clock:SetRate(chosen,true) end
    end
    if custom and (not g.Runing or g.gamespeed==custom) then other(b,custom)
    elseif custom then custom=nil end
    local extraHeight=0
    for _,rate in ipairs(extras) do
        local r=v.rows[rate]
        if r and (r.button.isDisposed or r.button.parent~=l or r.button.name~=r.name) then
            if not r.button.isDisposed then r.button.onClick:RemoveCapture(r.click) end
            r=nil
        end
        if not r then r=createRow(v,rate);v.rows[rate]=r end
        extraHeight=extraHeight+r.button.height+l.lineGap
    end
    -- The authored four-row list has no scroll pane and ends two UI units
    -- above speedBtn. Extend upwards so all six rows retain full touch areas.
    v.height=v.baseHeight+extraHeight
    if l.height~=v.height then sizeList(v,v.height) end
end

function clock:OnInit() attachMenu(self) end
function clock:OnAfterLoad() attachMenu(self) end
function clock:OnRender()
    local time=CS.UnityEngine.Time
    local now=time and time.realtimeSinceStartup
    if type(now)=="number" then
        if not resumeRate and nextCheck and now>=nextCheck-0.2 and now<nextCheck then return end
        nextCheck=now+0.2
    end
    attachMenu(self)
    local ok,err=pcall(syncHud)
    if not ok and self.lastError~=tostring(err) then self.lastError=tostring(err);print("[MobileClock] "..self.lastError) end
end
function clock:OnLeave()
    leaveView()
    self.menu,self.lastError,nextCheck,custom=nil,nil,nil,nil
end
