local ui=GameMain:GetMod("ACSFieldPlanMenu")
local kinds={"Plant","DisciplePlant"}
local labels={Plant="农田",DisciplePlant="药田"}
local hotkeys={Plant="ACS_AutoPlanFarm",DisciplePlant="ACS_AutoPlanHerbField"}
-- The stock area menu passes its MainList entry to ChangeMode, which copies
-- the entry's Icon to the public UILogicModeBase.icon field.
local icons={["res/Sprs/ui/icon_plantarea1"]="Plant",["res/Sprs/ui/icon_plantarea2"]="DisciplePlant"}
local entered,current,registered,button,host,shownKind

local function title(kind) return "自动规划"..labels[kind] end
local function number(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function homeMap()
    local x=CS.XiaWorld
    local w=x.World.Instance
    if w and not GameMain:IsLoading() and (w.GameMode==x.g_emGameMode.Normal or w.GameMode==x.g_emGameMode.HardCore) then
        return w.map
    end
end
local function live(r) return current==r and entered and homeMap()==r.map end
local function clear()
    local r=current
    current=nil
    if r and r.phase=="scan" and r.onPreview then r.core:CancelPreview(r.onPreview) end
end
local function finish(r,text)
    if not live(r) then return end
    current=nil
    if text then world:ShowMsgBox(text,title(r.kind)) end
end

local pick
local function scan(r,key)
    r.phase="scan"
    local function previewReady(plan,why)
        if not live(r) or r.phase~="scan" or r.onPreview~=previewReady then return end
        if not plan then finish(r,why or "无法规划这片土壤。");return end
        r.phase="confirm"
        local caption=string.format("%s · %s · 共 %d 格",labels[r.kind],plan.terrainLabel,plan.count)
        local used=false
        world:ShowSelectBox(caption,{"确认创建"..labels[r.kind],"重新选格","取消"},1,1,function(rows)
            if used or not live(r) or r.phase~="confirm" then return end
            used=true
            local choice=rows and number(rows.Count)==1 and number(rows[0])
            if choice~=0 and choice~=1 then finish(r);return end
            r.phase="waiting"
            r.next=function()
                if choice==1 then pick(r);return end
                r.phase="commit"
                local started,msg=r.core:BeginApply(r.map,plan,function(ok,result)
                    if live(r) and r.phase=="commit" then
                        if ok and not (result or ""):find("「种植」",1,true) then
                            result=(result or "种植区已建好。").." 点新田的「种植」选择作物。"
                        end
                        finish(r,result or "本次未能创建种植区。")
                    end
                end)
                if not started then finish(r,msg or "当前不能创建种植区。") end
            end
        end)
    end
    r.onPreview=previewReady
    local started,why=r.core:BeginPreview(r.map,r.kind,key,previewReady)
    if not started then finish(r,why or "当前不能计算地块。") end
end

pick=function(r)
    local logic=GameMain:GetMod("_LogicMode",true)
    if not logic or logic.pLogicMode then finish(r,"请先结束当前地图选点，再规划田地。");return end
    r.phase="pick"
    local request={Self=ui,KC="InLight",HeadMsg="点要规划"..labels[r.kind].."的土壤，沿同种土壤相连处划满；点返回取消"}
    r.info=request
    request.Check=function(_,m,k)
        if m~=r.map or not live(r) or r.phase~="pick" or r.info~=request then return false end
        return r.core:CheckSeed(m,r.kind,number(k))
    end
    request.Apply=function(_,m,k,mode)
        if m~=r.map or not live(r) or r.phase~="pick" or r.info~=request then return end
        local key=number(k)
        if not r.core:CheckSeed(m,r.kind,key) then return end
        r.phase="waiting"
        r.next=function()
            if mode:GetLogicMode() then
                if mode.tbInfo~=request then finish(r);return end
                return false
            end
            scan(r,key)
        end
    end
    world:EnterUILuaMode("TableCtrl",request)
end

function ui:Open(kind)
    if not labels[kind] then return end
    local windows=GameMain:GetMod("Windows",true)
    local wnd=windows and windows:GetWindow("ModListWindow")
    if wnd and wnd.window and wnd.window.isShowing then wnd:Hide() end
    local map=homeMap()
    if not entered or not map then world:ShowMsgBox("请先进入门派主地图。",title(kind));return end
    if current and live(current) and current.phase=="commit" then return end
    local logic=GameMain:GetMod("_LogicMode",true)
    if logic and logic.pLogicMode then
        if not current or current.phase~="pick" then world:ShowMsgBox("请先结束当前地图选点。",title(kind)) end
        return
    end
    clear()
    local core=GameMain:GetMod("ACSFieldPlan",true)
    if not core or not core.BeginPreview then world:ShowMsgBox("田地规划尚未就绪。",title(kind));return end
    local r={map=map,kind=kind,core=core,phase="waiting"}
    current=r
    r.next=function() pick(r) end
end

local function areaKind()
    local x=CS.XiaWorld
    local mgr=x.UILogicMgr and x.UILogicMgr.Instance
    if mgr and mgr.Mode==x.g_emUILogicMode.Area then
        local mode=mgr:GetCurMode()
        return mode and icons[mode.icon]
    end
end
local function hud()
    local game=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local pane=game and game.UIInfo
    local map=entered and homeMap()
    local phase=current and current.phase
    local kind=map and not current and areaKind()
    local caption=kind and title(kind)
    if phase=="scan" then caption="正在计算 · 取消" elseif phase=="commit" then caption="正在创建"..labels[current.kind] end
    if button and (button.isDisposed or pane~=host) then
        if not button.isDisposed then button:Dispose() end
        button,host=nil,nil
    end
    if not pane or not caption then
        if button then button.visible=false end
        return
    end
    if not button then
        local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
        local b=ok and obj and obj.asButton
        if not b then
            if ok and obj then obj:Dispose() end
            obj=UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton")
            b=obj and obj.asButton
            if not b then if obj then obj:Dispose() end;return end
            local icon=b:GetChild("icon")
            if icon then icon.visible=false end
        end
        button,host=b,pane
        b.name="ACSFieldPlanAction"
        pane:AddChild(b)
        b.onClick:Add(function(ctx)
            if ctx then ctx:StopPropagation() end
            if button~=b or not b.visible or not entered or not homeMap() then return end
            if current then
                if live(current) and current.phase=="scan" then clear() end
            elseif shownKind and areaKind()==shownKind then ui:Open(shownKind) end
        end)
    end
    -- The game reuses one area mode instance for different toolbar commands.
    -- Resolve the current command again on tap instead of binding the first kind.
    shownKind=kind
    if button.title~=caption then button.title=caption end
    button.visible=true
    if GameMain.ACSRightButton then GameMain.ACSRightButton(pane,button,42)
    else button:SetSize(170,44);button:SetXY(math.max(0,pane.width-182),math.max(0,pane.height*0.25)) end
end

local function register()
    local menu=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if menu and menu~=registered and menu.register then
        for _,kind in ipairs(kinds) do menu:register("地图工具",title(kind),function() ui:Open(kind) end) end
        registered=menu
    end
end
function ui:OnSetHotKey()
    local rows={}
    for i,kind in ipairs(kinds) do
        rows[i]={ID=hotkeys[kind],Name=title(kind),Type="Mod",InitialKey1="",InitialKey2="",IgnoreCombinationkeys=""}
    end
    return rows
end
function ui:OnHotKey(id,state)
    if state=="down" then for _,kind in ipairs(kinds) do if hotkeys[kind]==id then self:Open(kind);return end end end
end
function ui:OnEnter() entered=true;register() end
function ui:OnRender()
    if not entered then return end
    if not registered then register() end
    local r=current
    if r and not live(r) then clear()
    elseif r and r.next then
        local f=r.next;r.next=nil
        local ok,value=pcall(f)
        if not ok then finish(r,"田地规划中断，请检查当前地图。");print("[ACSFieldPlanMenu] "..tostring(value))
        elseif value==false and live(r) then r.next=f end
    elseif r and r.phase=="pick" then
        local logic=GameMain:GetMod("_LogicMode",true)
        local mode=logic and logic:GetMode("TableCtrl")
        if not mode or not logic.pLogicMode or mode.tbInfo~=r.info then clear() end
    end
    local ok,why=pcall(hud)
    if not ok and self.lastError~=tostring(why) then self.lastError=tostring(why);print("[ACSFieldPlanMenu] "..self.lastError) end
end
function ui:OnLoad() clear();if button and not button.isDisposed then button.visible=false end end
function ui:OnSyncLoad() self:OnLoad() end
function ui:OnLeave()
    self:OnLoad();entered=false
    if button and not button.isDisposed then button:Dispose() end
    button,host=nil,nil
end
