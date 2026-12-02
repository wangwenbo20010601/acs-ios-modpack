local canvas = GameMain:GetMod("ACSGreatPainterCanvas")
local active, view, nextCheck
local function message(t) world:ShowMsgBox(t, "超级符师") end
local function valid(v)
    return active and view==v and v.window.isShowing and not v.window.willhide and v.window.contentPane==v.pane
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

local function inBreakthrough(w)
    return w.UIInfo.m_Mode.selectedIndex==2 and w.BrokenCallBack~=nil
end
local function chosen(v)
    if v.window.fakeFu then return v.watermark end
    return v.window.SelectName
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
local function quick(v)
    local w=v.window
    if not inBreakthrough(w) then message("请在符修突破的本命符画面操作。");return end
    local id=chosen(v)
    if not id or id=="" then message("请先选一张本命符，或为伪符选一个水印。");return end
    local cb=w.BrokenCallBack
    local who=w.npc
    local labels={}
    for i=1,12 do labels[i]=i.." 倍" end
    choose(v,"选择本命符画符倍率",labels,function(power)
        if not inBreakthrough(w) or w.BrokenCallBack~=cb or w.npc~=who or chosen(v)~=id then
            message("画符目标已改变，请重新选择。");return
        end
        -- Consume this one-shot callback before invoking it. Native OnHide
        -- otherwise treats a non-null callback as an abandoned breakthrough.
        local deferred=w.waithide
        assert(type(deferred)=="boolean","无法读取本命符窗口状态")
        local mouse=deferred and CS.MapRender.Instance.MousePainter
        local hide=w.Hide
        assert(deferred and mouse or type(hide)=="function","无法关闭本命符窗口")
        w.BrokenCallBack=nil
        assert(w.BrokenCallBack==nil,"无法接管本次画符结算")
        local ok,err=pcall(function() cb(id,1,power,true) end)
        if deferred then w.willhide=true;mouse.enabled=false else w:Hide() end
        if not ok then error("原生画符结算返回错误："..tostring(err),0) end
    end)
end
local function watermark(v)
    if not v.window.fakeFu then message("请先在画符列表选空白伪符。");return end
    local spells=GameMain:GetMod("ACSGreatPainter"):Spells()
    local labels={"清除水印"}
    for _,s in ipairs(spells) do labels[#labels+1]=s.name end
    local actor,session=v.window.npc,v.window.CallBack or v.window.BrokenCallBack
    choose(v,"伪符水印",labels,function(i)
        local w=v.window
        if not w.fakeFu or w.npc~=actor or (w.CallBack or w.BrokenCallBack)~=session then return end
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
        b:GetChild("icon").visible=false
        v.fallback[b]=true
    end
    b.name="ACSPainter_"..key
    b.title=title
    v.buttons[key]=b
    v.pane:AddChild(b)
    b.onClick:Add(guarded(v,function() action(v,true) end))
end
local function attach(v)
    button(v,"quick","快速画符+",quick)
    button(v,"watermark","伪符水印",watermark)
    button(v,"predict","预测品质",predict)
    local ui=v.window.UIInfo
    if ui.m_n54 then listen(v,ui.m_n54.onTouchEnd,function() if valid(v) then v.dirty=true end end) end
    if ui.m_n25 then listen(v,ui.m_n25.onClickItem,function()
        if valid(v) then v.dirty=true end
    end) end
    if ui.m_n51 then listen(v,ui.m_n51.onClick,function() if valid(v) then v.dirty=true end end) end
    listen(v,v.pane.onRemovedFromStage,function() if view==v then release() end end)
end
local function layout(v)
    local w=v.window
    local keys={"predict","watermark","quick"}
    v.buttons.quick.visible=inBreakthrough(w)
    v.buttons.watermark.visible=w.fakeFu==true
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
    if not w or not w.isShowing or w.willhide or w.drawSave or not w.contentPane or not w.UIInfo then release();return end
    if not view or view.window~=w or view.pane~=w.contentPane then
        release()
        view={window=w,pane=w.contentPane,buttons={},events={},fallback={}}
        local ok,err=pcall(attach,view)
        if not ok then release();error(err,0) end
    end
    local v=view
    if v.watermark and (not w.fakeFu or v.material:GetTexture("_Temp")~=v.markTexture) then
        v.watermark,v.markTexture,v.material=nil,nil,nil
        v.buttons.watermark.title="伪符水印"
    end
    local id=chosen(v)
    if id~=v.id then v.id=id;v.dirty=true;v.buttons.predict.title="预测品质" end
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
