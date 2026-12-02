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
    local fallback = not b
    if fallback then
        if found and object then object:Dispose() end
        b = assert(UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton"),"无法创建人物详情控件")
        b:GetChild("icon").visible = false
    end
    b.name, b.title = name, title
    v.controls[#v.controls+1] = b
    v.pane:AddChild(b)
    if direction then
        b.onClick:Add(function()
            if not usable(v) then return end
            local ok,err = pcall(cycle,v,direction)
            if not ok then world:ShowMsgBox("切换人物失败。\n"..tostring(err),"人物详情") end
        end)
    end
    if fallback then v.fallback[b] = true end
    return b
end

local function layout(v)
    local width,height=v.pane.width,v.pane.height
    if width==v.width and height==v.height then return end
    v.width,v.height=width,height
    for i,b in ipairs(v.controls) do
        if GameMain.ACSPanelButton then GameMain.ACSPanelButton(v.pane,b,i,true)
        else
            local cell=math.min(80,width)
            b:SetSize(cell,36)
            b:SetXY(math.max(0,width-cell-12),54+(i-1)*40)
            if v.fallback[b] then
                b:GetChild("background"):SetSize(cell,36)
                local label=b:GetChild("title");label:SetSize(cell,36);label:SetXY(0,0)
            end
        end
    end
end

local function attach(v)
    v.grip=addControl(v,"ACSDiscipleDragGrip","拖动")
    addControl(v,"ACSPreviousDisciple","上一位",-1)
    addControl(v,"ACSNextDisciple","下一位",1)
    layout(v)
    local window=v.window
    v.oldArea=window.dragArea
    window.dragArea=v.grip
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
        view = {pane=pane,window=window,controls={},fallback={}}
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
