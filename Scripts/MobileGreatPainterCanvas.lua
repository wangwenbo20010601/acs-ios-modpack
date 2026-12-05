local canvas = GameMain:GetMod("ACSGreatPainterCanvas")
local active, view, nextCheck, pendingDrawing
local function message(t) world:ShowMsgBox(t, "超级符师") end
local function field(w,name,...)
    if xlua and xlua.access then return xlua.access(w,name,...) end
    if select("#",...)==0 then return w[name] end
    w[name]=...
end

local function child(v,name)
    if v.pane.GetChild then return v.pane:GetChild(name) end
    local ui=v.window.UIInfo
    return ui and ui["m_"..name]
end
local function valid(v)
    return active and view==v and not v.settling and v.window.isShowing
        and not v.window.willhide and v.window.contentPane==v.pane
end
local function restoreDescription(v)
    local old=v.description
    v.description=nil
    if old and not old.field.isDisposed then
        if old.field.text==old.painted then old.field.text=old.native end
        if old.autosize and old.field.autoSize==old.autosize then old.field.autoSize=old.nativeAutoSize end
    end
end
local function release()
    local v=view
    view=nil
    if not v then return end
    pcall(restoreDescription,v)
    if v.markTexture then
        pcall(function()
            if v.material:GetTexture("_Temp")==v.markTexture then v.material:SetTexture("_Temp",nil) end
        end)
    end
    for _,entry in ipairs(v.events) do pcall(entry[1].Remove,entry[1],entry[2]) end
    for item,tip in pairs(v.tooltips) do
        pcall(function()
            if not item.isDisposed and item.data==tip.id and item.tooltips==tip.applied then
                item.tooltips=tip.original
            end
        end)
    end
    for _,b in pairs(v.buttons) do if not b.isDisposed then b:Dispose() end end
end
local function listen(v,event,f)
    if event then event:Add(f);v.events[#v.events+1]={event,f} end
end
local function guarded(v,f)
    return function(...)
        if not valid(v) then return end
        local ok,err=pcall(f,...)
        if not ok then message(tostring(err)) end
    end
end

local function selectionPane(v)
    local list,description=child(v,"n76"),child(v,"txtn5")
    if list and list.visible and list.onStage~=false and description and description.visible
        and description.onStage~=false then return list,description end
end

local function selectedEntry(list)
    if not list then return end
    local index=list.selectedIndex
    if index==nil then return end
    index=Lib.ToNumber(index)
    if index<0 then return end
    if list.ItemIndexToChildIndex then index=Lib.ToNumber(list:ItemIndexToChildIndex(index)) end
    if index>=0 and index<Lib.ToNumber(list.numChildren) then return list:GetChildAt(index) end
end

local function entryId(v,item)
    if not item or item.isDisposed or item.grayed then return end
    local value=item.data
    if type(value)=="string" and value~="" then
        local def=CS.XiaWorld.PracticeMgr.Instance:GetSpellDef(value)
        if def and def.Name==value then return value end
    end
    local label=item.text
    if not label or label=="" then return end
    if not v.spellIds then
        v.spellIds={}
        for _,spell in ipairs(GameMain:GetMod("ACSGreatPainter"):Spells()) do
            if v.spellIds[spell.name]~=nil then v.spellIds[spell.name]=false
            else v.spellIds[spell.name]=spell.id end
        end
    end
    return v.spellIds[label] or nil
end

local function drawingOrders(actor,ids)
    local commands=actor:CheckCommand("PaintCharm",false)
    local result=ids or {}
    if commands then
        for i=0,Lib.ToNumber(commands.Count)-1 do
            local cmd=commands[i]
            local id=Lib.ToNumber(cmd.ID)
            if ids then
                if not ids[id] and cmd.OwnerThing==actor then return cmd end
            else result[id]=true end
        end
    end
    if not ids then return result end
end

local function queueRequest(v)
    local actor=field(v.window,"npc")
    local game=CS.XiaWorld.World and CS.XiaWorld.World.Instance
    if not actor or not actor.IsValid or not actor.IsPlayerThing or not game or actor.map~=game.map then return end
    return {actor=actor,map=game.map,existing=drawingOrders(actor),
        previousDialog=CS.Wnd_Message and CS.Wnd_Message.Newest}
end

local function rushDrawing(request)
    local actor=request.actor
    local game=CS.XiaWorld.World.Instance
    if not game or game.map~=request.map or not actor.IsValid or actor.map~=request.map then return end
    local cmd=drawingOrders(actor,request.existing)
    if not cmd then return end
    local engine=actor.JobEngine
    if engine and engine.CurJob and engine.CurJob.CMD==cmd then return true end
    if actor.AtG and actor.CanDoAction and engine and engine:CanInterruptJob()
        and cmd:CheckCouldBeFind_Sec(actor,0) then
        local job=CS.XiaWorld.JobMgr.Instance:CreateJob("JobPaintCharm",cmd)
        if job then
            engine:BeginJobImmediately(job)
            if engine.CurJob==job then return true end
        end
    end
    message("画符已加入队列。弟子暂时无法中断当前任务或到达符纸。")
    return true
end

local function queueDrawing(request)
    if not request or rushDrawing(request) then return end
    local dialog=CS.Wnd_Message and CS.Wnd_Message.Newest
    if not dialog or dialog==request.previousDialog or not dialog.isShowing then return end
    local expected=XT and XT("多次画符") or "多次画符"
    if field(dialog,"title")==expected and Lib.ToNumber(field(dialog,"mode"))==3 then
        request.dialog=dialog
        pendingDrawing=request
    end
end

local function checkPendingDrawing()
    local request=pendingDrawing
    if not request then return end
    local current=CS.Wnd_Message and CS.Wnd_Message.Newest
    if current==request.dialog and request.dialog.isShowing then return end
    pendingDrawing=nil
    if current==nil or current==request.dialog then rushDrawing(request) end
end

local function chosen(v)
    local list=selectionPane(v)
    if list then
        local item=selectedEntry(list)
        if item then return entryId(v,item) end
        return entryId(v,v.clicked) or field(v.window,"SelectName")
    end
    if field(v.window,"fakeFu") then return v.watermark end
    return field(v.window,"SelectName")
end

local function describe(id,fake)
    -- A rank 2 sheet applies a 1× coefficient. The native drawing callback
    -- owns the actual sheet, including its rank, and supplies the final score.
    local painter=GameMain:GetMod("ACSGreatPainter")
    return painter:DescribeSpell(id,fake and 0.6 or 1)
end

local function descriptions(details)
    local lines={}
    for _,effect in ipairs(details.effects) do lines[#lines+1]=effect.label.." "..effect.value end
    return #lines>0 and lines or {"当前符文无可显示的固定数值。"}
end

local function showEffect(v)
    local fake=field(v.window,"fakeFu")==true
    local details=describe(chosen(v),fake)
    if not details then return end
    local lines=descriptions(details)
    table.insert(lines,1,fake and "100% 品质 · 二品符纸 · 伪符折算" or "100% 品质 · 二品符纸")
    if details.description~="" then table.insert(lines,1,details.description:gsub("\\n","\n").."\n") end
    lines[#lines+1]="\n其他符纸按其品阶调整，手绘按实际品质结算。"
    world:ShowMsgBox(table.concat(lines,"\n"),details.name.." · 符文效果")
end

local function refreshTooltip(v,item)
    if not item or item.isDisposed or type(item.data)~="string" then return end
    local id,original=item.data,item.tooltips
    local old=v.tooltips[item]
    if old and old.id==id and old.applied==original then return end
    if old and old.applied==original then original=old.original end
    local details=describe(id,false)
    if not details then return end
    local effects=descriptions(details)
    local shown=(original and original~="" and original.."\n\n" or "")..
        "100% 品质 · 二品符纸\n"..table.concat(effects,"\n")
    item.tooltips=shown
    v.tooltips[item]={id=id,original=original,applied=shown}
end

local function refreshDescription(v,details)
    local _,description=selectionPane(v)
    local component=description and (description.asCom or description)
    local field=component and component:GetChild("title")
    if not field or not details then restoreDescription(v);return end
    local old=v.description
    if old and old.field~=field then restoreDescription(v);old=nil end
    local native=field.text
    if old and native==old.painted then native=old.native end
    local lines={details.name,details.description:gsub("\\n","\n"),"","100% 品质 · 二品符纸"}
    for _,line in ipairs(descriptions(details)) do lines[#lines+1]=line end
    local painted=table.concat(lines,"\n")
    if not old then
        local gui=CS.FairyGUI
        local auto=gui and gui.AutoSizeType and gui.AutoSizeType.Height
        old={field=field,nativeAutoSize=field.autoSize,autosize=auto}
        if auto then field.autoSize=auto end
        v.description=old
    end
    old.native,old.painted=native,painted
    if field.text~=painted then field.text=painted end
end
local function choose(v,caption,labels,apply)
    local choice={}
    v.choice=choice
    world:ShowSelectBox(caption,labels,1,1,guarded(v,function(rows)
        if v.choice~=choice then return end
        v.choice=nil
        if rows and Lib.ToNumber(rows.Count)==1 then
            local i=Lib.ToNumber(rows[0])+1
            if labels[i] then apply(i) end
        end
    end))
end
local function finish(v,id,power,forceUntemplated)
    local w=v.window
    local key=power and "BrokenCallBack" or "CallBack"
    local callback=assert(field(w,key),"本次画符已经结束。")
    local deferred=field(w,"waithide")
    assert(type(deferred)=="boolean","无法读取画符窗口状态。")
    local mouse=deferred and CS.MapRender.Instance.MousePainter
    assert(deferred and mouse or not deferred and w.Hide,"无法关闭画符窗口。")
    local fake=field(w,"fakeFu")==true
    local request
    if not power then
        local ok,prepared=pcall(queueRequest,v)
        if ok then request=prepared end
    end
    -- OnHide cancels a still-pending breakthrough. Consume the callback
    -- first and leave all item production and material costs to the game.
    field(w,key,nil)
    assert(field(w,key)==nil,"无法接管本次画符结算。")
    v.settling=true
    local ok,err=pcall(function()
        if power then callback(id,1,power,forceUntemplated or fake)
        else callback(id,1,nil,fake) end
    end)
    if deferred then w.willhide=true;mouse.enabled=false else w:Hide() end
    if not ok then error("原生画符结算返回错误："..tostring(err),0) end
    pcall(queueDrawing,request)
end
local function selectedSpell(v)
    local id=chosen(v)
    if id and id~="" then return id end
    message("请先选一张符。画伪符时请先选水印。")
end
local function finishPerfect(v,id)
    local w=v.window
    if field(w,"BrokenCallBack") then
        local power=Lib.ToNumber(field(w,"selectpower") or 1)
        finish(v,id,power)
    else
        finish(v,id)
    end
end
local function resumePerfect(v)
    local request=v.starting
    if not request then return end
    if not valid(v) or CS.UnityEngine.Time.realtimeSinceStartup>request.deadline
        or field(v.window,"npc")~=request.actor or chosen(v)~=request.id then
        v.starting=nil
        return
    end
    if selectionPane(v) then return end
    v.starting=nil
    finishPerfect(v,request.id)
end
local function perfect(v)
    if v.starting then return end
    local id=selectedSpell(v)
    if not id then return end
    if not selectionPane(v) then finishPerfect(v,id);return end
    local start=child(v,"n80")
    if not start or not start.visible or start.grayed then return end
    v.starting={id=id,actor=field(v.window,"npc"),deadline=CS.UnityEngine.Time.realtimeSinceStartup+2}
    start.onClick:Call()
    resumePerfect(v)
end
local function quick(v)
    local w=v.window
    local id=selectedSpell(v)
    if not id then return end
    local cb=field(w,"BrokenCallBack")
    local who=field(w,"npc")
    local labels={}
    for i=1,12 do labels[i]=i.." 倍" end
    choose(v,"选择本命符画符倍率",labels,function(power)
        if not cb or field(w,"BrokenCallBack")~=cb or field(w,"npc")~=who or chosen(v)~=id then
            message("画符目标已改变，请重新选择。");return
        end
        finish(v,id,power,true)
    end)
end
local function watermark(v)
    if not field(v.window,"fakeFu") then message("请先在画符列表选空白伪符。");return end
    local spells=GameMain:GetMod("ACSGreatPainter"):Spells()
    local labels={"清除水印"}
    for _,s in ipairs(spells) do labels[#labels+1]=s.name end
    local actor=field(v.window,"npc")
    local session=field(v.window,"CallBack") or field(v.window,"BrokenCallBack")
    choose(v,"伪符水印",labels,function(i)
        local w=v.window
        if not field(w,"fakeFu") or field(w,"npc")~=actor
            or (field(w,"CallBack") or field(w,"BrokenCallBack"))~=session then return end
        local s=spells[i-1]
        local tex
        if s then
            local practice=CS.XiaWorld.PracticeMgr.Instance
            local def=assert(practice:GetSpellDef(s.id),"符文定义已失效")
            tex=assert(practice:GetSpellTemplateTex(def.Template),"无法读取符文水印")
        end
        local material=CS.MapRender.Instance.PainRender.sharedMaterial
        material:SetTexture("_Temp",tex)
        v.watermark,v.markTexture,v.material=s and s.id,tex,material
        v.buttons.watermark.title=s and ("水印·"..s.name) or "伪符水印"
    end)
end
local function button(v,key,title,action)
    local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
    local b=ok and obj and obj.asButton
    if not b then
        if ok and obj then obj:Dispose() end
        b=assert(UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton"),"未能创建画符工具按钮")
        v.fallback[b]=true
    end
    b.name="ACSPainter_"..key
    b.title=title
    v.buttons[key]=b
    v.pane:AddChild(b)
    local icon=b.GetChild and b:GetChild("icon")
    if icon then icon.visible=false end
    b.onClick:Add(guarded(v,function(ctx)
        if ctx then ctx:StopPropagation() end
        action(v,true)
    end))
end
local function attach(v)
    button(v,"perfect","一键画符 100%",perfect)
    button(v,"effects","符文效果",showEffect)
    button(v,"quick","本命符倍率",quick)
    button(v,"watermark","伪符水印",watermark)
    for _,name in ipairs({"n25","n76"}) do
        local picker=child(v,name)
        if picker then
            listen(v,picker.onClickItem,function(ctx)
                if valid(v) and ctx then
                    if name=="n76" then v.clicked=ctx.data end
                    pcall(refreshTooltip,v,ctx.data)
                end
            end)
            if picker.GetChildAt then
                for i=0,Lib.ToNumber(picker.numChildren)-1 do pcall(refreshTooltip,v,picker:GetChildAt(i)) end
            end
        end
    end
    listen(v,v.pane.onRemovedFromStage,function() if view==v then release() end end)
end
local function layout(v)
    local w=v.window
    local keys={"watermark","quick"}
    local selecting=selectionPane(v)~=nil
    local breakthrough=field(w,"BrokenCallBack")~=nil
    v.buttons.quick.visible=not selecting and breakthrough
    v.buttons.watermark.visible=not selecting and field(w,"fakeFu")==true
    local perfectButton=v.buttons.perfect
    perfectButton.visible=(breakthrough or field(w,"CallBack")~=nil) and (not selecting or v.details~=nil)
    local effectsButton=v.buttons.effects
    effectsButton.visible=not selecting and v.details~=nil
    if perfectButton.visible or effectsButton.visible then
        local picker=child(v,"n25")
        local width=math.max(1,math.min(150,v.pane.width-12))
        local pickerX=picker and picker.x or v.pane.width-width-8
        local x=math.max(0,math.min(v.pane.width-width-6,pickerX))
        local y=math.max(0,(picker and picker.y or 38)-35)
        local start=selecting and child(v,"n80")
        if start then
            x=math.max(0,math.min(v.pane.width-width-6,start.x+start.width-width))
            y=math.max(0,start.y-36)
        end
        if perfectButton.width~=width or perfectButton.height~=32 then
            perfectButton:SetSize(width,32)
            if v.fallback[perfectButton] then
                perfectButton:GetChild("background"):SetSize(width,32)
                perfectButton:GetChild("title"):SetSize(width,32)
            end
        end
        if perfectButton.x~=x or perfectButton.y~=y then perfectButton:SetXY(x,y) end
        if effectsButton.visible then
            local effectsWidth=math.max(1,math.min(103,x-4))
            if effectsButton.width~=effectsWidth or effectsButton.height~=32 then
                effectsButton:SetSize(effectsWidth,32)
                if v.fallback[effectsButton] then
                    effectsButton:GetChild("background"):SetSize(effectsWidth,32)
                    effectsButton:GetChild("title"):SetSize(effectsWidth,32)
                end
            end
            local effectsX=math.max(0,x-effectsWidth-4)
            if effectsButton.x~=effectsX or effectsButton.y~=y then effectsButton:SetXY(effectsX,y) end
        end
    end
    if GameMain.ACSPanelButton then
        local i=0
        for _,key in ipairs(keys) do
            local b=v.buttons[key]
            if b.visible then i=i+1;GameMain.ACSPanelButton(v.pane,b,i,false) end
        end
        return
    end
    local right=math.max(1,v.pane.width-60)
    local cell=math.min(128,math.max(1,(right-12)/3))
    for _,key in ipairs(keys) do
        local b=v.buttons[key]
        if b.visible then
            b:SetSize(cell,40);b:SetXY(math.max(0,right-cell),6)
            if v.fallback[b] then
                b:GetChild("background"):SetSize(cell,40)
                local caption=b:GetChild("title");caption:SetSize(cell,40);caption:SetXY(0,0)
            end
            right=right-cell-4
        end
    end
end
local function refresh()
    local w=CS.Wnd_FuPatinter and CS.Wnd_FuPatinter.Instance
    if not w or not w.isShowing or w.willhide or not w.contentPane or field(w,"drawSave")==true then release();return end
    if not view or view.window~=w or view.pane~=w.contentPane then
        release()
        view={window=w,pane=w.contentPane,buttons={},events={},fallback={},tooltips={}}
        local ok,err=pcall(attach,view)
        if not ok then release();error(err,0) end
    end
    local v=view
    if v.watermark and (not field(w,"fakeFu") or v.material:GetTexture("_Temp")~=v.markTexture) then
        v.watermark,v.markTexture,v.material=nil,nil,nil
        v.buttons.watermark.title="伪符水印"
    end
    local id=chosen(v)
    local fake=field(w,"fakeFu")==true
    if id~=v.id or fake~=v.fake then
        v.id,v.fake=id,fake
        local ok,details=pcall(describe,id,fake)
        v.details=ok and details or nil
    end
    pcall(refreshDescription,v,v.details)
    layout(v)
    resumePerfect(v)
end
function canvas:OnEnter()
    pendingDrawing=nil
    if xlua and xlua.private_accessible and CS.Wnd_FuPatinter then pcall(xlua.private_accessible,CS.Wnd_FuPatinter) end
    if xlua and xlua.private_accessible and CS.Wnd_Message then pcall(xlua.private_accessible,CS.Wnd_Message) end
    active,nextCheck=true,nil
end
function canvas:OnLeave() active=false;pendingDrawing=nil;release() end
function canvas:OnRender()
    if not active then return end
    local t=CS.UnityEngine.Time.realtimeSinceStartup
    if type(t)=="number" then
        if nextCheck and t<nextCheck and t>=nextCheck-0.2 then return end
        nextCheck=t+0.2
    end
    pcall(checkPendingDrawing)
    local ok,err=pcall(refresh)
    if not ok and self.lastError~=tostring(err) then self.lastError=tostring(err);print("[ACSGreatPainterCanvas] "..self.lastError) end
end
