local ui=GameMain:GetMod("ACSMobileLibraryWindow")
local running,view,nextPoll=false,nil,0

-- The native list renderer consumes allesoshowlist, then applies its other
-- filters and binds the normal copy/learn actions. Some lists belong to the
-- library dictionary directly, so never clear or write through an old list.
local function field(w,name,value)
    if xlua and xlua.access then
        if value~=nil then return xlua.access(w,name,value) end
        return xlua.access(w,name)
    end
    local f=assert(w:GetType():GetField(name,CS.System.Reflection.BindingFlags.__CastFrom(52)),name)
    if value~=nil then f:SetValue(w,value) else return f:GetValue(w) end
end
local function refresh(w)
    local flags=CS.System.Reflection.BindingFlags.__CastFrom(52)
    local method=assert(w:GetType():GetMethod("CheckEsoLise",flags),"找不到藏经阁的秘籍筛选接口")
    method:Invoke(w,nil)
end

local function choose(v)
    local previous=field(v.win,"allesoshowlist")
    assert(previous,"请先在左栏选择「全部秘籍」。")
    if v.filtered and previous==v.filtered then
        field(v.win,"allesoshowlist",v.previous)
        refresh(v.win)
        v.previous,v.filtered=nil,nil
        v.button.title="灵气上限"
        return
    end
    local data=GameMain:GetMod("ACSMobileLibrary"):MaxLingBooks()
    local filtered=CS.System.Activator.CreateInstance(previous:GetType())
    for _,id in ipairs(data) do filtered:Add(id) end
    field(v.win,"allesoshowlist",filtered)
    local ok,err=pcall(refresh,v.win)
    if not ok then field(v.win,"allesoshowlist",previous);error(err) end
    v.previous,v.filtered=previous,filtered
    v.button.title="灵气上限 ✓"
    if #data==0 then world:ShowMsgBox("馆藏中尚无直接提高人物灵气上限的秘籍。","藏经阁") end
end

local function detach()
    local v=view
    view=nil
    if not v then return end
    if not v.win.isDisposed and v.filtered and field(v.win,"allesoshowlist")==v.filtered then
        field(v.win,"allesoshowlist",v.previous)
        if v.win.isShowing then refresh(v.win) end
    end
    if not v.list.isDisposed then
        v.list:SetXY(v.list.x,v.list.y-v.offset)
        v.list:SetSize(v.list.width,v.list.height+v.offset)
    end
    if not v.button.isDisposed then v.button:Dispose() end
end
local function poll()
    local windowType=CS and CS.Wnd_CangJingGeWindow
    local w=windowType and windowType.Instance
    if not w or not w.isShowing or w.isDisposed then detach();return end
    local pane=w.contentPane
    if not pane then return end
    if view and (view.win~=w or view.pane~=pane or view.button.isDisposed) then detach() end
    if not view then
        local list=pane:GetChild("gonglist") or field(w,"UIInfo").m_gonglist
        if not list or list.height<100 then return end
        local made,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
        if not made or not obj then obj=UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton") end
        local b=assert(obj and obj.asButton,"找不到藏经阁按钮")
        local v={win=w,pane=pane,list=list,button=b,offset=40}
        b.title="灵气上限";b.name="ACSMaxLingCategory"
        local icon=b:GetChild("icon")
        if icon then icon.visible=false end
        local label=b:GetTextField()
        if label then
            label.autoSize=CS.FairyGUI.AutoSizeType.Shrink
            label.align=CS.FairyGUI.AlignType.Center
            label.verticalAlign=CS.FairyGUI.VertAlignType.Middle
            local fmt=label.textFormat;fmt.size=22;label.textFormat=fmt
        end
        b.onClick:Add(function(ctx)
            if ctx then ctx:StopPropagation() end
            if view~=v or not w.isShowing then return end
            local ok,err=pcall(choose,v)
            if not ok then world:ShowMsgBox("无法筛选馆藏："..tostring(err),"藏经阁") end
        end)
        list.parent:AddChild(b)
        list:SetSize(list.width,list.height-v.offset)
        list:SetXY(list.x,list.y+v.offset)
        view=v
    end
    local v=view
    if v.filtered and field(w,"allesoshowlist")~=v.filtered then
        -- A tap on a native category replaces the source list itself.
        v.filtered,v.previous=nil,nil
        v.button.title="灵气上限"
    end
    local list,b=v.list,v.button
    if b.width~=list.width or b.height~=v.offset-4 then b:SetSize(list.width,v.offset-4) end
    if b.x~=list.x or b.y~=list.y-v.offset then b:SetXY(list.x,list.y-v.offset) end
end
function ui:OnEnter() running=true;nextPoll=0 end
function ui:OnRender()
    if not running then return end
    local clock=CS and CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)~="number" or now<nextPoll then return end
    nextPoll=now+0.2
    local ok,err=pcall(poll)
    if not ok and self.lastError~=tostring(err) then self.lastError=tostring(err);print("[藏经阁] "..self.lastError) end
end
function ui:OnLeave() running=false;pcall(detach) end
