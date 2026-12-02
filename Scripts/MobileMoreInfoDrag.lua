-- ShowGridMoreInfo 1.0 writes the terrain readout (Wnd_GameMain.UIInfo.m_n32).
-- InGame.fui embeds the red Tip_PopPanel in WindowGameMain.n178 (NewNewTips).
-- The red X is a sibling of the embedded panel. Move their common parent.
local mod=GameMain:GetMod("MobileMoreInfoDrag")
local running,view,nextCheck=false,nil,nil
local saved

local function showing(v)
    if not running or view~=v or v.win.isDisposed or v.win.onStage==false or v.grip.isDisposed or v.pane.isDisposed
        or not v.pane.visible or v.inner.isDisposed or not v.inner.visible then return end
    if v.hud then
        if v.win.parent~=v.hud then return end
    elseif not v.win.isShowing or v.win.contentPane~=v.pane then return end
    return v.win.parent
end

local function clamp(x, min, max)
    return math.min(max,math.max(min,x))
end

local function bounds(obj,pane)
    return obj:TransformRect(CS.UnityEngine.Rect(0,0,obj.width,obj.height),pane)
end

local function layout(v)
    local p,g=v.pane,v.grip
    local title=v.inner:GetChild("n3")
    local x,y,width,height=4,2,p.width*0.65,26
    if title then
        local r=bounds(title,p)
        x,y=math.max(0,r.x),math.max(0,r.y)
        width,height=r.width,clamp(r.height,24,34)
    end
    -- Keep the element indicator and the red X at the far right clickable.
    local icon=v.inner:GetChild("n8")
    local right=icon and bounds(icon,p).x-2 or p.width*0.70
    local close=v.close and bounds(v.close,p)
    if close then right=math.min(right,close.x-2) end
    width=math.max(1,math.min(width,right-x))
    local second=v.inner:GetChild("n11")
    if second then
        local nextY=bounds(second,p).y
        if nextY>y then height=math.min(height,nextY-y) end
    end
    height=math.max(1,math.min(height,p.height-y))
    if width~=g.width or height~=g.height then
        local clear=CS.UnityEngine.Color.clear
        g:DrawRect(width,height,0,clear,clear)
    end
    if x~=g.x or y~=g.y then g:SetXY(x,y) end
    local left=close and math.min(0,close.x) or 0
    local top=close and math.min(y,close.y) or y
    local lastX=close and math.max(p.width,close.x+close.width) or p.width
    local lastY=close and math.max(y+height,close.y+close.height) or y+height
    v.header=CS.UnityEngine.Rect(left,top,lastX-left,lastY-top)
end

-- The mobile tooltip lives under a right-anchored HUD shell. Expose a
-- separate, visible touch tab at its upper left, outside the item text.
local function placeTab(v)
    local tab=v.tab
    if not tab then return end
    local host=tab.parent
    local row=v.pane:TransformRect(v.header,host)
    local x=clamp(row.x,0,math.max(0,host.width-tab.width))
    local y=math.max(0,row.y-tab.height)
    if v.hud and row.x>=tab.width+3 then x,y=row.x-tab.width-3,row.y end
    y=clamp(y,0,math.max(0,host.height-tab.height))
    if math.abs(tab.x-x)>0.25 or math.abs(tab.y-y)>0.25 then tab:SetXY(x,y) end
end

local function position(v,remember)
    local parent=showing(v)
    if not parent or v.adjusting or parent.width<=0 or parent.height<=0 then return end
    if not remember and not saved then placeTab(v);return end
    local p,w=v.pane,v.win
    -- Keep the whole title row (including Close) in view. Other rows can pass
    -- the bottom edge so a tall card can still be placed anywhere on the map.
    local row=p:TransformRect(v.header,parent)
    local rangeX=math.max(0,parent.width-row.width)
    local rangeY=math.max(0,parent.height-row.height)
    local left=math.min(0,parent.width-row.width)
    local x,y
    if remember then
        x,y=clamp(row.x,left,left+rangeX),clamp(row.y,0,rangeY)
        saved={x=rangeX>0 and (x-left)/rangeX or (saved and saved.x or 0),
               y=rangeY>0 and y/rangeY or (saved and saved.y or 0)}
    else
        x,y=left+saved.x*rangeX,saved.y*rangeY
    end
    if math.abs(x-row.x)>0.25 or math.abs(y-row.y)>0.25 then
        v.adjusting=true
        w:SetXY(w.x+x-row.x,w.y+y-row.y)
        v.adjusting=false
    end
    placeTab(v)
end

local function bindTouch(v,handle)
    local function point(ctx)
        local parent=showing(v)
        local input=ctx.inputEvent
        if parent and input then return parent:GlobalToLocal(input.position),input.touchId end
    end
    handle.onTouchBegin:Add(function(ctx)
        if v.touch then return end
        local p,id=point(ctx)
        if not p then return end
        v.touch={id=id,x=p.x,y=p.y,windowX=v.win.x,windowY=v.win.y}
        ctx:CaptureTouch()
        ctx:StopPropagation()
    end)
    local function move(ctx,finished)
        local touch=v.touch
        if not touch then return end
        local p,id=point(ctx)
        if not p or id~=touch.id then return end
        local dx,dy=p.x-touch.x,p.y-touch.y
        if touch.moved or math.abs(dx)+math.abs(dy)>2 then
            touch.moved=true
            v.adjusting=true
            v.win:SetXY(touch.windowX+dx,touch.windowY+dy)
            v.adjusting=false
            position(v,true)
        end
        if finished then v.touch=nil end
        ctx:StopPropagation()
    end
    handle.onTouchMove:Add(function(ctx) move(ctx,false) end)
    handle.onTouchEnd:Add(function(ctx) move(ctx,true) end)
end

local function release()
    local v=view
    if not v then return end
    view=nil
    if not v.win.isDisposed then
        if v.reposition then v.win.onPositionChanged:Remove(v.reposition) end
    end
    if v.changedTouch and not v.pane.isDisposed then v.pane.touchable=false end
    if v.tab and not v.tab.isDisposed then v.tab:Dispose() end
    if not v.grip.isDisposed then v.grip:Dispose() end
end

local function attach(w,pane,inner,hud,close)
    local g=CS.FairyGUI.GGraph()
    local v={win=w,pane=pane,inner=inner,hud=hud,close=close,grip=g}
    view=v
    g.name="ACSMoreInfoTitleDrag"
    pane:AddChild(g)
    layout(v)
    if not pane.touchable then pane.touchable=true;v.changedTouch=true end
    bindTouch(v,g)
    local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
    local tab=ok and obj and obj.asButton
    if not tab then
        if ok and obj then obj:Dispose() end
        tab=UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton").asButton
    end
    v.tab=tab
    tab.name,tab.title="ACSMoreInfoGrip","拖动"
    if tab.pivotAsAnchor then tab:SetPivot(0,0,false) end
    tab:SetSize(70,34)
    local bg=tab:GetChild("background")
    if bg then bg:SetSize(tab.width,tab.height);bg:SetXY(0,0) end
    local icon=tab:GetChild("icon")
    if icon then icon.visible=false end
    local text=tab:GetTextField()
    if text then
        text.autoSize=CS.FairyGUI.AutoSizeType.Shrink
        text.singleLine=true
        text.align=CS.FairyGUI.AlignType.Center
        text.verticalAlign=CS.FairyGUI.VertAlignType.Middle
        local format=text.textFormat
        format.size=20
        text.textFormat=format
        text:SetSize(tab.width,tab.height);text:SetXY(0,0)
        text.touchable=false
    end
    -- A mobile HUD sibling keeps the tab outside the red panel's clipping
    -- rectangle and above the right-side actions. The red X remains native.
    local host=hud or pane
    tab.sortingOrder=(w.sortingOrder or 0)+1
    host:AddChild(tab)
    bindTouch(v,tab)
    -- Wnd_TipPopPanel.OnShowUpdate repositions a reused popup; OnUpdate may
    -- reposition it again two frames later. Restore user placement on each
    -- native layout change, without overwriting a finger's live drag.
    v.reposition=function() position(v,false) end
    w.onPositionChanged:Add(v.reposition)
    position(v,false)
end

local function popup()
    local main=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local hud=main and main.UIInfo
    if hud and not hud.isDisposed then
        local raw=hud:GetChild("n178")
        local shell=raw and raw.asCom
        if shell and not shell.isDisposed and shell.onStage~=false and shell.visible then
            local child=shell:GetChild("n227")
            local inner=child and child.asCom
            local close=shell:GetChild("n226")
            if inner and not inner.isDisposed and inner.visible and close then return shell,shell,inner,hud,close end
        end
    end
    -- Some builds open the same details as an independent FairyGUI.Window.
    -- Only one of the mobile shell and the independent popup owns the grip.
    local cls=CS.Wnd_TipPopPanel
    local w=cls and cls.Instance
    local pane=w and not w.isDisposed and w.isShowing and w.contentPane
    if pane and not pane.isDisposed and pane.visible then return w,pane,pane end
end

local function refresh()
    local w,pane,inner,hud,close=popup()
    if not w then release();return end
    if view and (view.win~=w or view.pane~=pane or view.inner~=inner or view.grip.isDisposed) then release() end
    if not view then attach(w,pane,inner,hud,close)
    else layout(view);position(view,false) end
end

function mod:OnEnter()
    running,nextCheck=true,nil
end
function mod:OnRender()
    if not running then return end
    local unity=CS.UnityEngine
    local now=unity.Time and unity.Time.realtimeSinceStartup
    if type(now)=="number" then
        if nextCheck and now<nextCheck and now>=nextCheck-0.20 then return end
        nextCheck=now+0.20
    end
    local ok,err=pcall(refresh)
    if not ok then
        release()
        if self.lastError~=tostring(err) then self.lastError=tostring(err);print("[MobileMoreInfoDrag] "..self.lastError) end
    end
end
function mod:OnLeave()
    running,saved,nextCheck=false,nil,nil
    release()
end
function mod:OnSave() return saved and {x=saved.x,y=saved.y} or {} end
function mod:OnLoad(data)
    release()
    saved,nextCheck=nil,nil
    if type(data)~="table" then return end
    local x,y=tonumber(data.x),tonumber(data.y)
    if x and y and x>=0 and x<=1 and y>=0 and y<=1 then saved={x=x,y=y} end
end
function mod:NeedSyncData() return true end
function mod:OnSyncSave() return self:OnSave() end
function mod:OnSyncLoad(data) self:OnLoad(data) end
