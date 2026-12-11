local ui=GameMain:GetMod("ACSFieldWallMenu")
local title="规划农田和药田围墙"
local hotkey="ACS_PlanFieldWalls"
local entered,session,pending,registered=false,0,nil,nil
local summaryWindow,revision=nil,0
local lastMaterial
local pick
local fieldLabels={Plant="农田",DisciplePlant="药田"}

local function number(v)
    if v~=nil then return type(v)=="number" and v or Lib.ToNumber(v) end
end

local function homeMap()
    local e=CS.XiaWorld
    local w=e.World.Instance
    if w and not GameMain:IsLoading() and (w.GameMode==e.g_emGameMode.Normal or w.GameMode==e.g_emGameMode.HardCore) then
        return w.map
    end
end

local function ownedField(area,map)
    return area and area.map==map and area.def and fieldLabels[area.def.Name]
        and area.Camp==CS.XiaWorld.Fight.g_emFightCamp.Player
        and CS.XiaWorld.AreaMgr.Instance:FindAreaByID(number(area.ID))==area
end

local function fieldAt(map,key)
    if not key or not map:KeyVaild(key) then return end
    local space=map.Things:GetThingAtGrid(key,CS.XiaWorld.g_emThingType.Space)
    local area=space and space.ParentArea
    if ownedField(area,map) then return area end
end

-- Capture the selected area before closing the connector; closing a window
-- can change the native selection. Still resolve the anchor again at commit.
local function selectedField(map)
    local e=CS.XiaWorld
    local select=e.UILogicMode_Select and e.UILogicMode_Select.Instance
    local logic=e.UILogicMgr and e.UILogicMgr.Instance
    if not select or not logic or logic:GetCurMode()~=select then return end
    local a=select.CurSelectArea
    if ownedField(a,map) then
        local cells=a.m_lisGrids
        if cells then
            for i=0,number(cells.Count)-1 do
                local key=number(cells[i])
                if fieldAt(map,key)==a then return key,a end
            end
        end
    end
    if select.SelectThings and number(select.SelectThings.Count)>1 then return end
    local t=select.CurSelectThing
    if not t or not t.IsValid or t.map~=map then return end
    local types=e.g_emThingType
    if t.ThingType~=types.Plant and t.ThingType~=types.Space then return end
    local space=t.ThingType==types.Space and t or t.SpaceThing
    if space then
        local key=number(t.Key)
        local area=fieldAt(map,key)
        if area and space.ParentArea==area and map.Things:GetThingAtGrid(key,types.Space)==space then return key,area end
    end
end

local function valid(id,map)
    return entered and session==id and homeMap()==map
end

local function defer(id,map,fn,mode,request)
    pending=function()
        if not valid(id,map) then return end
        if mode then
            if mode.tbInfo and mode.tbInfo~=request then return end
            if mode:GetLogicMode() then return false end
        end
        fn()
    end
end

local function choose(id,map,caption,options,fn)
    local used=false
    world:ShowSelectBox(caption,options,1,1,function(rows)
        if used or not valid(id,map) then return end
        used=true
        if not rows or number(rows.Count)~=1 then return end
        local i=number(rows[0])+1
        if options[i] then defer(id,map,function() fn(i) end) end
    end)
end

local function closeSummary()
    if summaryWindow and summaryWindow.window and not summaryWindow.window.isDisposed and summaryWindow.window.isShowing then
        summaryWindow:Hide()
    end
end

local function escape(s)
    return s:gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
end

local function showSummary(id,map,summary,choices,fn)
    -- The title of WindowSelectCommon is a single-line label. Keep the full
    -- boundary and obstruction counts in the body of the native rich window.
    local simple=GameMain:GetMod("SimpleWindow",true)
    if not simple then return choose(id,map,summary,choices,fn) end
    local name="ACS_FieldWallPreview"
    local w=simple:GetWindow(name)
    if w and (not w.window or w.window.isDisposed) then
        simple.tbWindow[name]=nil
        if simple.tbWindowClass then simple.tbWindowClass[name]=nil end
        w=nil
    end
    w=w or simple:CreateWindow(name)
    summaryWindow=w
    revision=revision+1
    local shown=revision
    local html={(escape(summary):gsub("\n","<br/>"))}
    for i,choice in ipairs(choices) do
        html[#html+1]=string.format("<a href='%d_%d'><font color='#477666'>%s</font></a>",shown,i,escape(choice))
    end
    local function render()
        local root=CS.FairyGUI.GRoot.inst
        local width,height=math.min(560,root.width-18),math.min(390,root.height-12)
        w:SetSize(width,height)
        local pane=w.window.contentPane
        pane:SetSize(width,height,true)
        if pane.m_frame then pane.m_frame:SetSize(width,height) end
        if pane.m_html then pane.m_html:SetSize(width-34,height-55);pane.m_html:SetXY(16,46) end
        w.window:SetXY((root.width-width)/2,(root.height-height)/2)
        w:SetTitle("围墙规划")
        w:SetHtml(table.concat(html,"<br/><br/>"))
    end
    w.OnShown=render
    function w:OnObjectEvent(kind,_,ctx)
        if kind~="onClickLink" or revision~=shown or not valid(id,map) or not self.window.isShowing then return end
        local token,index=tostring(ctx.data):match("^(%d+)_(%d+)$")
        local i=tonumber(index)
        if tonumber(token)~=shown or not choices[i] then return end
        revision=revision+1
        self:Hide()
        defer(id,map,function() fn(i) end)
    end
    w:Show()
    render()
    if GameMain.ACSTrackWindow then GameMain.ACSTrackWindow(w.window,function() w:Hide() end) end
end

local function stats(existing,blocked,gates)
    return string.format("已有墙或规划 %d 格，受阻 %d 格，保留通行入口 %d 格。",existing,blocked,gates)
end

local function report(result)
    local text
    if result.created>0 then
        text=string.format("已放置 %d 格围墙施工规划，弟子会按建造工作安排施工。",result.created)
    elseif result.blocked>0 or result.failed>0 then text="当前没有新增围墙规划。"
    else text="边界已处理，没有需要新增的围墙。" end
    text=text.."\n"..stats(result.existing,result.blocked,result.gates)
    if result.failed>0 then text=text.."另有 "..result.failed.." 格提交失败，可检查地图后重试。" end
    world:ShowMsgBox(text,title)
end

local function preferredMaterial(materials)
    for _,material in ipairs(materials) do
        if material.name==lastMaterial then return material end
    end
    return materials[1]
end

local function closeMaterials()
    local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
    if menu then menu:Close(ui) end
end

local function preview(id,map,key,area,core,materials,material)
    local function stillHere()
        if fieldAt(map,key)==area then return true end
        world:ShowMsgBox("所选田地已改变，请重新点选。",title)
    end
    if not stillHere() then return end
    local plan,reason=core:Preview(map,area,material and material.name)
    if not plan then world:ShowMsgBox(reason or "无法计算田地边界。",title);return end
    local kind=fieldLabels[area.def.Name]
    local label=area.Name
    if label and label~="" and label~=kind then kind=kind.."「"..label.."」" end
    local wall=material and material.label or "默认墙材"
    local summary=string.format("%s · %s\n边界 %d 格，可规划 %d 格。%s",
        kind,wall,plan.total,plan.buildable,stats(plan.existing,plan.blocked,plan.gates))
    if plan.noEntry or plan.buildable==0 then
        local why=plan.noEntry and "没有可保留的对外通道，已停止规划。"
            or (plan.blocked>0 and "剩余边界受阻，没有可下施工规划的格子。" or "没有需要新增围墙的格子。")
        showSummary(id,map,summary.."\n"..why,{"重新选田","关闭"},function(i)
            if i==1 then pick(id,map,core) end
        end)
        return
    end
    local function apply(current,selected)
        if not stillHere() then return end
        local result,why=core:Apply(map,area,current)
        if result then
            if selected then lastMaterial=selected.name end
            report(result)
        else world:ShowMsgBox(why or "施工规划未能提交，请重新选择田地。",title) end
    end
    local function applyMaterial(selected)
        if not stillHere() then return end
        local updated,why=core:Preview(map,area,selected.name)
        if not updated or updated.signature~=plan.signature then
            world:ShowMsgBox(why or "田地形状已改变，请重新预览。",title)
            return
        end
        if updated.noEntry or updated.buildable==0 then
            world:ShowMsgBox("所选墙材在当前边界没有可建位置。",title)
            return
        end
        apply(updated,selected)
    end
    local function chooseMaterial()
        local rows,labels={},{}
        for j,m in ipairs(materials) do
            local label="用"..m.label.."规划围墙"
            rows[j]={id=m.name,label=label,material=m}
            labels[j]=label
        end
        local menu=GameMain:GetMod("ACSMobileScrollMenu",true)
        local used=false
        if menu and menu:Show(ui,{
            title="选择墙材并规划",
            rows=rows,
            searchable=true,
            active=function() return valid(id,map) end,
            choose=function(row)
                if used or not valid(id,map) then return end
                used=true
                closeMaterials()
                defer(id,map,function() applyMaterial(row.material) end)
            end,
            back=function()
                closeMaterials()
                if valid(id,map) then preview(id,map,key,area,core,materials,material) end
            end
        }) then return end
        labels[#labels+1]="返回预览"
        choose(id,map,"选择墙材并规划",labels,function(j)
            if materials[j] then applyMaterial(materials[j])
            else preview(id,map,key,area,core,materials,material) end
        end)
    end
    local choices={"确认规划 "..plan.buildable.." 格"..wall.."围墙"}
    if #materials>1 then choices[#choices+1]="更换墙材并规划" end
    choices[#choices+1]="重新选田"
    choices[#choices+1]="取消"
    showSummary(id,map,summary,choices,function(i)
        if i==#choices then return end
        if i==#choices-1 then pick(id,map,core);return end
        if i==1 then apply(plan,material) else chooseMaterial() end
    end)
end

pick=function(id,map,core)
    local used=false
    local request={Self=ui,KC="InLight",HeadMsg="点选一块农田或药田中的任意一格；点返回取消"}
    request.Check=function(_,m,k)
        if not used and m==map and valid(id,map) and fieldAt(m,number(k)) then return true end
        return false,"请选择本门农田或药田中的一格。"
    end
    request.Apply=function(_,m,k,mode)
        if used or m~=map or not valid(id,map) then return end
        local key=number(k)
        local area=fieldAt(map,key)
        if not area then return end
        used=true
        defer(id,map,function()
            local options=core:Materials(map) or {}
            preview(id,map,key,area,core,options,preferredMaterial(options))
        end,mode,request)
    end
    world:EnterUILuaMode("TableCtrl",request)
end

function ui:CanOpen(area)
    local map=homeMap()
    return entered and map and ownedField(area,map)
end

function ui:Open()
    local map=homeMap()
    local key,area
    if entered and map then key,area=selectedField(map) end
    local windows=GameMain:GetMod("Windows",true)
    local window=windows and windows:GetWindow("ModListWindow")
    if window and window.window and window.window.isShowing then window:Hide() end
    if not entered or not map then world:ShowMsgBox("请先进入门派主地图。",title);return end
    local logic=GameMain:GetMod("_LogicMode",true)
    if logic and logic.pLogicMode then
        local picker=logic:GetMode("TableCtrl")
        if not picker or not picker.tbInfo or picker.tbInfo.Self~=self then
            world:ShowMsgBox("请先结束当前地图选点，再规划围墙。",title)
        end
        return
    end
    local core=GameMain:GetMod("ACSFieldWalls",true)
    if not core or not core.Preview then world:ShowMsgBox("围墙规划模块尚未加载。",title);return end
    session=session+1
    local id=session
    closeSummary()
    closeMaterials()
    defer(id,map,function()
        if logic and logic.pLogicMode then return end
        if area and fieldAt(map,key)==area then
            local options=core:Materials(map) or {}
            preview(id,map,key,area,core,options,preferredMaterial(options))
        else pick(id,map,core) end
    end)
end

local function register()
    local adapter=GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter~=registered and adapter.register then
        adapter:register("地图工具",title,function() ui:Open() end)
        registered=adapter
    end
end

function ui:OnSetHotKey()
    return {{ID=hotkey,Name=title,Type="Mod",InitialKey1="",InitialKey2="",IgnoreCombinationkeys=""}}
end
function ui:OnHotKey(id,state)
    if id==hotkey and state=="down" then self:Open() end
end
function ui:OnEnter() entered=true;register() end
function ui:OnRender()
    if not entered then return end
    if not registered then register() end
    local action=pending
    if not action then return end
    pending=nil
    local ok,result=pcall(action)
    if not ok then
        print("[ACSFieldWallMenu] "..tostring(result))
        world:ShowMsgBox("围墙规划未能完成，请检查当前田地的施工规划。",title)
    elseif result==false then pending=action end
end
local function resetMenu()
    session=session+1
    pending=nil
    closeSummary()
    closeMaterials()
end
function ui:OnSave() return {lastMaterial=lastMaterial} end
function ui:OnLoad(data)
    lastMaterial=type(data)=="table" and type(data.lastMaterial)=="string" and data.lastMaterial or nil
    resetMenu()
end
function ui:OnLeave()
    resetMenu()
    entered,registered,lastMaterial=false,nil,nil
end
