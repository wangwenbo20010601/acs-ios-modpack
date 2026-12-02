-- The red item details popup is Wnd_TipPopPanel. Wnd_GameMain.PanelThingInfo
-- is the selection strip and must remain anchored above the command buttons.
local mod=GameMain:GetMod("MobileItemDetailDrag")
local active,view,nextCheck=false,nil,nil
local savedX,savedY

local function selectedItem(window)
    -- Inspect the popup's target first (shelf/bag items can differ from selection).
    local ok,target=pcall(function() return window.thing end)
    if ok and target then return target.ThingType==g_emThingType.Item end
    local sel=CS.XiaWorld.UILogicMode_Select.Instance
    local list=sel and sel.SelectThings
    return list and Lib.ToNumber(list.Count)==1 and list[0] and list[0].ThingType==g_emThingType.Item
end

local function clampGrip(v)
    local w,g=v.window,v.grip
    local parent=w.parent
    if not parent or parent.width<=0 or parent.height<=0 then return end
    local r=g:TransformRect(CS.UnityEngine.Rect(0,0,g.width,g.height),parent)
    local x=math.max(0,math.min(parent.width-r.width,r.x))
    local y=math.max(0,math.min(parent.height-r.height,r.y))
    if x~=r.x or y~=r.y then w:SetXY(w.x+x-r.x,w.y+y-r.y) end
end

local function release()
    local v=view
    if not v then return end
    view=nil
    local w=v.window
    if not w.isDisposed then
        if v.onDrag then
            w.onDragMove:Remove(v.onDrag)
            w.onDragEnd:Remove(v.onDrag)
        end
        if w.dragArea==v.grip then
            w.dragArea=(v.oldArea and not v.oldArea.isDisposed) and v.oldArea or nil
        end
    end
    if v.touchChanged and not v.pane.isDisposed then v.pane.touchable=false end
    if not v.grip.isDisposed then v.grip:Dispose() end
end

local function sizeGrip(v)
    local pane=v.pane
    local name=pane:GetChild("n3")
    local x,y,width,height=4,2,pane.width*0.65,26
    if name then
        x,y=math.max(0,name.x),math.max(0,name.y)
        width,height=name.width,math.max(24,math.min(34,name.height))
    end
    -- The elemental icon and the red close button occupy the right end.
    width=math.max(1,math.min(width,pane.width*0.70-x))
    height=math.max(1,math.min(height,pane.height-y))
    local g=v.grip
    if g.width~=width or g.height~=height then g:SetSize(width,height) end
    if g.x~=x or g.y~=y then g:SetXY(x,y) end
end

local function attach(w,pane)
    local g=CS.FairyGUI.GGraph()
    local v={window=w,pane=pane,grip=g,oldArea=w.dragArea}
    view=v
    g.name="ACSItemDetailDragArea"
    pane:AddChild(g)
    sizeGrip(v)
    if not pane.touchable then pane.touchable=true;v.touchChanged=true end
    -- FairyGUI.Window draws a transparent hit rectangle for an empty GGraph,
    -- captures the initiating finger and routes dragging to the window itself.
    w.dragArea=g
    if savedX then w:SetXY(savedX,savedY);clampGrip(v) end
    v.onDrag=function()
        if active and view==v and not w.isDisposed and w.isShowing then
            clampGrip(v)
            savedX,savedY=w.x,w.y
        end
    end
    w.onDragMove:Add(v.onDrag)
    w.onDragEnd:Add(v.onDrag)
end

local function refresh()
    local cls=CS.Wnd_TipPopPanel
    local w=cls and cls.Instance
    local pane=w and not w.isDisposed and w.isShowing and w.contentPane
    if not pane or pane.isDisposed or not pane.visible or not selectedItem(w) then release();return end
    if view and (view.window~=w or view.pane~=pane or view.grip.isDisposed) then release() end
    if not view then attach(w,pane) else sizeGrip(view);if savedX then clampGrip(view) end end
end

function mod:OnEnter()
    active,nextCheck=true,nil
    if xlua and xlua.private_accessible and CS.Wnd_TipPopPanel then
        pcall(xlua.private_accessible,CS.Wnd_TipPopPanel)
    end
end
function mod:OnLeave()
    active,savedX,savedY=false,nil,nil
    release()
end
function mod:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if now and nextCheck and now<nextCheck and now>=nextCheck-0.20 then return end
    nextCheck=now and now+0.20
    local ok,err=pcall(refresh)
    if not ok then
        release()
        if self.lastError~=tostring(err) then self.lastError=tostring(err);print("[MobileItemDetailDrag] "..self.lastError) end
    end
end
