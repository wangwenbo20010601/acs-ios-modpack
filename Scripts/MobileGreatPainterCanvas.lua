local canvas = GameMain:GetMod("ACSGreatPainterCanvas")
local active, view, nextCheck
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
local function release()
    local v=view
    view=nil
    if not v then return end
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
    if v.summary and not v.summary.isDisposed then v.summary:Dispose() end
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

local function chosen(v)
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

local function refreshSummary(v,details,fake)
    if not v.summary then return end
    v.summary.visible=details~=nil
    if not details then return end
    local lines={details.name,"100% 品质","二品符纸"}
    if fake then lines[#lines+1]="伪符折算" end
    for i=1,math.min(2,#details.effects) do
        local effect=details.effects[i]
        lines[#lines+1]=effect.label.."\n"..effect.value
    end
    if #details.effects==0 then lines[#lines+1]="无固定数值" end
    if #details.effects>2 then lines[#lines+1]="更多见「符文效果」" end
    v.summary.text=table.concat(lines,"\n")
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
end
local function selectedSpell(v)
    local id=chosen(v)
    if id and id~="" then return id end
    message("请先选一张符。画伪符时请先选水印。")
end
local function perfect(v)
    local id=selectedSpell(v)
    if not id then return end
    local w=v.window
    if field(w,"BrokenCallBack") then
        local power=Lib.ToNumber(field(w,"selectpower") or 1)
        finish(v,id,power)
    else
        finish(v,id)
    end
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
        v.dirty=true
        v.buttons.watermark.title=s and ("水印·"..s.name) or "伪符水印"
    end)
end
local function predict(v,requested)
    local id=chosen(v)
    local label=v.buttons.predict
    if not id or id=="" then
        label.title="预测品质"
        if requested then message("请先选择符文，画伪符时可选择一个模板。") end
        return
    end
    local practice=CS.XiaWorld.PracticeMgr.Instance
    local ref=assert(practice:GetSpellSimple(id),"未能读取符文样本")
    local picture=assert(CS.MapRender.Instance.PaintPanel:GetPaintMainTexture("Painter"),"未能读取当前画布")
    local compare=CS.XiaWorld.CompareTexture
    local destroy=assert(CS.UnityEngine.Object.Destroy)
    -- Native scoring downsamples the painting to 32, then compares two
    -- 128x128 alpha masks. Calling Compare repeatedly leaves its two internal
    -- textures alive; prepare the same masks with explicit texture ownership.
    local function pixels(tex,size)
        local scaled=assert(compare.GetSimple(tex,size),"未能读取符文像素")
        local ok,data=pcall(function() return scaled:GetPixels32() end)
        if scaled~=tex then destroy(scaled) end
        if not ok then error(data,0) end
        return data
    end
    local sample=assert(compare.GetSimple(picture,32),"未能读取画符笔迹")
    local ok,score=pcall(function()
        if v.reference~=ref then
            local data=pixels(ref,128)
            local alpha={}
            for i=0,data.Length-1 do alpha[i]=data[i].a end
            v.alphas,v.reference=alpha,ref
        end
        local data=pixels(sample,128)
        local same,marked=0,0
        for i=0,data.Length-1 do
            local a,b=data[i].a,v.alphas[i]
            if a~=0 or b~=0 then
                marked=marked+1
                if math.abs(a-b)<76.5 then same=same+1 end
            end
        end
        return marked>0 and same/marked or 0
    end)
    destroy(sample)
    if not ok then error(score,0) end
    label.title=string.format("预测 %.0f%%",Lib.ToNumber(score)*100)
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
    button(v,"predict","预测品质",predict)
    local brush,picker=child(v,"n54"),child(v,"n25")
    if brush then listen(v,brush.onTouchEnd,function() if valid(v) then v.dirty=true end end) end
    if picker then
        listen(v,picker.onClickItem,function(ctx)
            if valid(v) then
                v.dirty=true
                if ctx then pcall(refreshTooltip,v,ctx.data) end
            end
        end)
        if picker.GetChildAt then
            for i=0,Lib.ToNumber(picker.numChildren)-1 do pcall(refreshTooltip,v,picker:GetChildAt(i)) end
        end
    end
    local ok,summary=pcall(function() return CS.FairyGUI.GTextField() end)
    if ok and summary then
        v.summary=summary
        summary.name="ACSPainter_EffectSummary"
        summary.touchable=false
        summary.visible=false
        summary.singleLine=false
        local gui=CS.FairyGUI
        summary.autoSize=gui.AutoSizeType.Height
        local format=summary.textFormat
        if format then
            format.size=15
            format.color=CS.UnityEngine.Color(1,0.93,0.74,1)
            summary.textFormat=format
        end
        summary:SetXY(10,77)
        summary:SetSize(91,215)
        v.pane:AddChild(summary)
    end
    listen(v,v.pane.onRemovedFromStage,function() if view==v then release() end end)
end
local function layout(v)
    local w=v.window
    local keys={"predict","watermark","quick"}
    local breakthrough=field(w,"BrokenCallBack")~=nil
    v.buttons.quick.visible=breakthrough
    v.buttons.watermark.visible=field(w,"fakeFu")==true
    local perfectButton=v.buttons.perfect
    perfectButton.visible=breakthrough or field(w,"CallBack")~=nil
    local effectsButton=v.buttons.effects
    effectsButton.visible=v.hasEffects==true
    -- Above the native spell list, outside its touch/scroll region.
    if perfectButton.visible or effectsButton.visible then
        local picker=child(v,"n25")
        local width=math.max(1,math.min(150,v.pane.width-12))
        local pickerX=picker and picker.x or v.pane.width-width-8
        local x=math.max(0,math.min(v.pane.width-width-6,pickerX))
        local y=math.max(0,(picker and picker.y or 38)-35)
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
        v.dirty=true
        v.buttons.predict.title="预测品质"
        local ok,details=pcall(describe,id,fake)
        v.hasEffects=ok and details~=nil
        refreshSummary(v,v.hasEffects and details or nil,fake)
    end
    layout(v)
    if v.dirty then
        v.dirty=false
        local ok=pcall(predict,v,false)
        if not ok then v.buttons.predict.title="预测品质" end
    end
end
function canvas:OnEnter()
    if xlua and xlua.private_accessible and CS.Wnd_FuPatinter then pcall(xlua.private_accessible,CS.Wnd_FuPatinter) end
    active,nextCheck=true,nil
end
function canvas:OnLeave() active=false;release() end
function canvas:OnRender()
    if not active then return end
    local t=CS.UnityEngine.Time.realtimeSinceStartup
    if type(t)=="number" then
        if nextCheck and t<nextCheck and t>=nextCheck-0.2 then return end
        nextCheck=t+0.2
    end
    local ok,err=pcall(refresh)
    if not ok and self.lastError~=tostring(err) then self.lastError=tostring(err);print("[ACSGreatPainterCanvas] "..self.lastError) end
end
