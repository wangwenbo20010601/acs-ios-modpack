local nav = GameMain:GetMod("MobileNpcNavigate")
local view, nextCheck
local active = false

local function usable(v)
    return v and active and v == view and v.window.isShowing and v.window.npc
        and not v.window.Open4YinTianTai and v.window.contentPane == v.pane
end

local function release()
    local v = view
    if not v then return end
    view = nil
    local window = v.window
    if not window.isDisposed then
        if v.onMove then
            window.onDragMove:Remove(v.onMove)
            window.onDragEnd:Remove(v.onMove)
        end
        if v.grip and window.dragArea == v.grip then
            local old = v.oldArea
            window.dragArea = old and not old.isDisposed and old or nil
        end
    end
    for _,b in ipairs(v.controls) do
        if not b.isDisposed then b.visible=false; b:Dispose() end
    end
end

-- Work in parent UI coordinates. A near-full-screen window must be allowed to
-- cross the edge, while its handle remains reachable for the return gesture.
local function keepGripInView(v)
    local w, grip = v.window, v.grip
    local parent = w.parent
    if not parent or parent.width <= 0 or parent.height <= 0 then return end
    local rect = grip:TransformRect(CS.UnityEngine.Rect(0,0,grip.width,grip.height),parent)
    local x = math.max(0, math.min(parent.width - rect.width, rect.x))
    local y = math.max(0, math.min(parent.height - rect.height, rect.y))
    if x ~= rect.x or y ~= rect.y then w:SetXY(w.x+x-rect.x, w.y+y-rect.y) end
end

local function cycle(v, direction)
    local window = v.window
    local map = CS.XiaWorld.World.Instance.map
    local list = map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    local count = Lib.ToNumber(list.Count)
    local start = direction == 1 and -1 or 0
    for i = 0, count - 1 do
        if list[i] == window.npc then start = i; break end
    end
    for step = 1, count do
        local npc = list[(start + direction*step) % count]
        if npc and npc ~= window.npc and npc.IsValid and npc.IsAlive and not npc.IsDeath and npc.map == map then
            local x,y = window.x,window.y
            window:SetNpcSelect(npc)
            if v.moved and usable(v) then
                window:SetXY(x,y)
                keepGripInView(v)
            end
            return
        end
    end
    world:ShowMsgBox("当前地图没有其他可切换的本门弟子。", "人物详情")
end

local function addControl(v, name, title, direction)
    local found, object = pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
    local b = found and object and object.asButton
    if not b then
        if found and object then object:Dispose() end
        b = assert(UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton"),"无法创建人物详情控件")
        b:GetChild("icon").visible = false
    end
    if b.pivotAsAnchor then b:SetPivot(0,0,false) end
    b.name, b.title = name, title
    v.controls[#v.controls+1] = b
    v.pane:AddChild(b)
    if direction then
        b.tooltips=title
        b.onClick:Add(function()
            if not usable(v) then return end
            local ok,err = pcall(cycle,v,direction)
            if not ok then world:ShowMsgBox("切换人物失败。\n"..tostring(err),"人物详情") end
        end)
    end
    return b
end

-- Resolve the generated FairyGUI fields and their authored child names. The
-- latter are also available when xLua exposes the component only as GComponent.
local function part(parent,field,name)
    if not parent then return end
    local ok,obj=pcall(function() return parent[field] end)
    if ok and obj and not obj.isDisposed then return obj end
    if parent.GetChild then return parent:GetChild(name) end
end

local function bounds(obj,pane)
    if not obj or obj.isDisposed or obj.width<=0 or obj.height<=0 then return end
    return obj:TransformRect(CS.UnityEngine.Rect(0,0,obj.width,obj.height),pane)
end

local function place(v,b,x,y,w,h)
    -- FairyGUI setters can restart relation/layout calculations. Leave a
    -- correctly positioned button untouched when the HUD is polled.
    w,h=math.max(1,math.floor(w)),math.max(1,math.floor(h))
    local resized=b.width~=w or b.height~=h
    if resized then b:SetSize(w,h) end
    if resized or not v.styled[b] then
        local bg=b.GetChild and b:GetChild("background")
        if bg then bg:SetSize(w,h);bg:SetXY(0,0) end
        local icon=b.GetChild and b:GetChild("icon")
        if icon then icon.visible=false end
        local label=(b.GetTextField and b:GetTextField()) or (b.GetChild and b:GetChild("title"))
        if label then
            if CS.FairyGUI then
                label.autoSize=CS.FairyGUI.AutoSizeType.Shrink
                label.singleLine=true
                label.align=CS.FairyGUI.AlignType.Center
                label.verticalAlign=CS.FairyGUI.VertAlignType.Middle
                local format=label.textFormat
                format.size=math.min(17,h-3)
                label.textFormat=format
            end
            label:SetSize(w,h);label:SetXY(0,0)
        end
        v.styled[b]=true
    end
    x,y=math.floor(x+0.5),math.floor(y+0.5)
    if b.x~=x or b.y~=y then b:SetXY(x,y) end
end

local function layout(v)
    local pane=v.pane
    local ui=v.window.UIInfo or pane
    local frame=part(ui,"m_frame","frame")
    local title=part(frame,"m_title","title") or (frame and frame.GetTextField and frame:GetTextField())
    local info=part(ui,"m_NpcInfo","NpcInfo")
    local name=bounds(title,pane)
    local sex=bounds(part(info,"m_n81","n81"),pane)
    local caption=bounds(part(info,"m_n84","n84"),pane)
    -- The authored 398x437 layout places the title in the main frame and
    -- the first property row at x=55..125; use proportions only if absent.
    local center=pane.width*0.54
    local extent=24
    local row=pane.height*0.07
    if name then
        local measured=title.textWidth
        local fraction=type(measured)=="number" and measured>0 and math.min(1,(measured+4)/title.width) or 1
        local ink=name.width*fraction
        local align=CS.FairyGUI and title.align
        center=name.x+name.width/2
        if align~=nil and align==CS.FairyGUI.AlignType.Left then center=name.x+ink/2 end
        if align~=nil and align==CS.FairyGUI.AlignType.Right then center=name.x+name.width-ink/2 end
        extent,row=ink/2,name.y+name.height/2
    end
    local gripCenter,top=pane.width*0.225,pane.height*0.13
    if sex then
        local left,right=sex.x,sex.x+sex.width
        top=sex.y
        if caption then
            left=math.min(left,caption.x)
            right=math.max(right,caption.x+caption.width)
            top=math.min(top,caption.y)
        end
        gripCenter=(left+right)/2
    end
    local gw,gh=math.min(50,pane.width),22
    local gx=math.max(0,math.min(pane.width-gw,gripCenter-gw/2))
    local gy=top-2-gh
    local navHeight,gap=26,4
    local ny=row-navHeight/2
    local room=math.min(center-extent-gap,pane.width-center-extent-gap)
    local bw=math.max(1,math.min(58,room))
    if room<28 then
        -- A title that fills the pane cannot share its baseline with two
        -- readable controls. Keep the name untouched and use its lower edge.
        bw=math.min(58,(pane.width-2*gap)/2)
        center=math.max(bw+gap,math.min(pane.width-bw-gap,center))
        extent=0
        ny=name and name.y+name.height+2 or row+navHeight/2
    end
    local left=center-extent-gap-bw
    local right=center+extent+gap
    -- A long visitor name can bring the left button into the portrait strip.
    -- Keep the arrows aligned to the name and raise the grip just enough.
    if gy<ny+navHeight and gy+gh>ny and
        ((gx<left+bw and gx+gw>left) or (gx<right+bw and gx+gw>right)) then gy=ny-gh-2 end
    local prevTitle,nextTitle="上一位","下一位"
    if bw<42 then prevTitle,nextTitle="‹","›" end
    if v.controls[2].title~=prevTitle then v.controls[2].title=prevTitle end
    if v.controls[3].title~=nextTitle then v.controls[3].title=nextTitle end
    place(v,v.controls[1],gx,math.max(0,gy),gw,gh)
    place(v,v.controls[2],left,ny,bw,navHeight)
    place(v,v.controls[3],right,ny,bw,navHeight)
end

local function attach(v)
    v.grip=addControl(v,"ACSDiscipleDragGrip","拖动")
    addControl(v,"ACSPreviousDisciple","上一位",-1)
    addControl(v,"ACSNextDisciple","下一位",1)
    layout(v)
    local window=v.window
    v.oldArea=window.dragArea
    window.dragArea=v.grip
    keepGripInView(v)
    v.onMove=function()
        if usable(v) then
            v.moved=true
            keepGripInView(v)
        end
    end
    window.onDragMove:Add(v.onMove)
    window.onDragEnd:Add(v.onMove)
end

local function refresh()
    local window = CS.Wnd_NpcInfo and CS.Wnd_NpcInfo.Instance
    if not window or not window.isShowing or window.Open4YinTianTai or not window.npc then release(); return end
    local pane = window.contentPane
    if not pane or pane.isDisposed then release(); return end
    if not view or view.pane ~= pane or view.window ~= window or view.grip.isDisposed then
        release()
        view = {pane=pane,window=window,controls={},styled={}}
        local ok,err = pcall(attach,view)
        if not ok then release(); error(err,0) end
    else
        layout(view)
    end
    if view.moved then keepGripInView(view) end
end

function nav:OnEnter() active, nextCheck = true, nil end
function nav:OnLeave() active = false; release() end
function nav:OnRender()
    if not active then return end
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if type(now) == "number" then
        if nextCheck and now < nextCheck and now >= nextCheck - 0.25 then return end
        nextCheck = now + 0.25
    end
    local ok,err=pcall(refresh)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        print("[MobileNpcNavigate] "..self.lastError)
    end
end
