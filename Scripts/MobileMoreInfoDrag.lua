-- ShowGridMoreInfo 1.0 writes the terrain readout (Wnd_GameMain.UIInfo.m_n32).
-- InGame.fui embeds the red Tip_PopPanel in WindowGameMain.n178 (NewNewTips).
-- The red X is a sibling of the embedded panel. Move their common parent.
local mod=GameMain:GetMod("MobileMoreInfoDrag")
local running,view,nextCheck=false,nil,nil
local saved

local shorterDescription={
    Item_Yao_BearPiMao=true,
    Item_XuanTianShangDiPai=true,
}
local attributes={"神识","根骨","魅力","悟性","机缘"}
local propertyNames={
    DeepPracticeSpeedSpecialCoefficient="修炼速度",
    MindStateBaseValue="心境基础值",
    ComfyTMin="舒适温度下限",
    ToleranceTMin="耐寒温度下限",
    ComfyTMax="舒适温度上限",
    ToleranceTMax="耐热温度上限",
}

local function number(value)
    if type(value)=="number" then return value end
    if value~=nil then return Lib.ToNumber(value) end
end

local function signed(value)
    local text=string.format("%+.2f",value):gsub("0+$",""):gsub("%.$","")
    return text
end

local function propertyLabel(key)
    local name=propertyNames[key]
    if name then
        local temperature=key:find("TMin",1,true) or key:find("TMax",1,true)
        return name,temperature and "[temperature]" or ""
    end
    local propertyMgr=CS.XiaWorld.PropertyMgr
    local def=propertyMgr and propertyMgr.Instance:GetDef(key)
    return def and def.DisplayName,def and def.DisplayValue or ""
end

local function modifierEffects(item)
    local def=item.def
    local equip=def.Item and def.Item.Equip
    if not equip or item.IsFaBao then return end

    local rows={}
    local modMgr=CS.XiaWorld.ModifierMgr.Instance
    local function modifier(key,scale)
        if not key or key=="" then return end
        local effect=modMgr:GetDef(key)
        if not effect or effect.Name~=key or type(scale)~="number" then return end
        local baseIndex=0
        for field in ((effect.BaseFive or "")..","):gmatch("([^,]*),") do
            baseIndex=baseIndex+1
            local label,value=attributes[baseIndex],tonumber(field)
            if label and value and value~=0 then
                rows[#rows+1]=label.." "..signed(scale*value)
            end
        end

        local props=effect.Properties
        if not props then return end
        local firstTemperature,secondTemperature
        for i=0,number(props.Count)-1 do
            local p=props[i]
            local label,fmt=propertyLabel(p.Name)
            if label then
                local temp=fmt:find("[temperature]",1,true)
                local percent=fmt:find("{0:P",1,true) or fmt:find("{0:p",1,true)
                local function add(value,unit,isBase)
                    value=number(value)
                    if not value or value==0 then return end
                    local shown=value*scale
                    if unit=="%" then shown=shown*100 end
                    rows[#rows+1]=label..(isBase and "基值 " or " ")..signed(shown)..unit
                end
                local unit=temp and "°C" or percent and "%" or ""
                if def.Name=="Item_Yao_BearPiMao" and p.Name=="ComfyTMin" then
                    firstTemperature=number(p.AddV)
                elseif def.Name=="Item_Yao_BearPiMao" and p.Name=="ToleranceTMin" then
                    secondTemperature=number(p.AddV)
                else add(p.AddV,unit) end
                add(p.AddP,"%")
                add(p.BAddV,unit,true)
                add(p.BAddP,"%",true)
            end
        end
        if firstTemperature and firstTemperature==secondTemperature then
            if firstTemperature~=0 then
                rows[#rows+1]="舒适与耐寒下限 "..signed(firstTemperature*scale).."°C"
            end
        else
            if firstTemperature and firstTemperature~=0 then
                rows[#rows+1]="舒适温度下限 "..signed(firstTemperature*scale).."°C"
            end
            if secondTemperature and secondTemperature~=0 then
                rows[#rows+1]="耐寒温度下限 "..signed(secondTemperature*scale).."°C"
            end
        end
    end

    local quality
    local stuff=item.StuffDef
    local material=stuff and stuff.Item and stuff.Item.BeMaterial
    if equip.Modifier and equip.Modifier~="" or not material then
        quality=number(item:GetQualityEquipValue(false))
    end
    -- EquipData.ToolModifier takes the main material coefficient in place of
    -- the quality multiplier. EquipData.Modifier always takes the latter.
    local scale=material and number(material.WorkSpeedCoefficientWhenBeMain) or quality
    modifier(equip.ToolModifier,scale)
    modifier(equip.Modifier,quality)
    if #rows>0 then return "佩戴效果："..table.concat(rows," · "),shorterDescription[def.Name] end
end

local function refinementEffects(item)
    local ling=number(item.LingPower) or 0
    local dao=number(item.DaoPower) or 0
    local you=number(item.YouPower) or 0
    if ling<=0 and dao<=0 and you<=0 then return end
    local rows={}
    if dao>0 or you>0 then
        local rank=number(item.Rate)
        local parts={}
        if rank then parts[#parts+1]="当前品阶 "..rank.." 品" end
        if you>0 then parts[#parts+1]="幽淬 "..you.." 次" end
        if dao>0 then parts[#parts+1]="道淬 "..dao.." 次" end
        rows[#rows+1]=table.concat(parts," · ")
    end
    -- Ordinary objects use their material/quality Accommodate coefficient.
    -- A ground artifact exposes its ceiling through the stored artifact data.
    local readable,value,label=pcall(function()
        if item.IsFaBao then
            return number(item.Fabao:GetProperty(CS.XiaWorld.Fight.g_emFaBaoP.MaxLing)),"法宝基础灵气上限"
        end
        return number(item.Accommodate),"容灵系数"
    end)
    if readable and value and value>0 and value<math.huge then
        local text=string.format("%.2f",value):gsub("0+$",""):gsub("%.$","")
        local effect=label.." "..text
        if not item.IsFaBao and ling>0 then
            local bonus=number(item.AccommodateAddv)
            if bonus and bonus>0 then effect=effect.."（灵淬加成 "..signed(bonus).."）" end
        end
        rows[#rows+1]=effect
    end
    local ok,fengshui=pcall(function()
        if (number(item.FSItemState) or 0)>0 then return item:GetFengshuiItemDesc() end
    end)
    return #rows>0 and table.concat(rows,"\n") or nil,ok and fengshui or nil
end

local function restoreDescription(v)
    local state=v.description
    v.description=nil
    if state and not state.field.isDisposed and state.field.text==state.painted then
        state.field.text=state.original
    end
end

local function paintDescription(v)
    local ok,field,supplement,replace,fengshui=pcall(function()
        local desc=v.inner:GetChild("Desc")
        local name=v.inner:GetChild("n3")
        if not desc or not name then return end
        local item
        if v.hud then
            -- The embedded mobile tip follows the map selection.
            local game=world or WorldLua
            item=game and game:GetSelectThing()
        else
            item=v.win.thing
        end
        if not item or not item.IsValid or not item.def.Item then return end
        -- The engine can change map selection one frame before updating the
        -- visible card. Match the rendered name before writing to the card.
        local expected=item:GetName()
        if not expected or expected=="" or not (name.text or ""):find(expected,1,true) then return end
        local validEffects,text,short=pcall(modifierEffects,item)
        if not validEffects then text,short=nil,nil end
        local refinedOk,refined,special=pcall(refinementEffects,item)
        if refinedOk and refined then text=text and (text.."\n"..refined) or refined end
        return desc,text,short,refinedOk and special or nil
    end)
    if not ok or not field or not (supplement or fengshui) then restoreDescription(v);return end
    local state=v.description
    if state and state.field~=field then restoreDescription(v);state=nil end
    local current=field.text
    local original=state and current==state.painted and state.original or current
    local value=supplement or ""
    if not replace and original and original~="" then
        value=value~="" and original.."\n\n"..value or original
    end
    if type(fengshui)=="string" then
        fengshui=fengshui:gsub("^%s+",""):gsub("%s+$","")
        if fengshui~="" and not value:find(fengshui,1,true) then
            value=value.."\n"..fengshui
        end
    end
    if current~=value then field.text=value end
    v.description={field=field,original=original,painted=value}
end

local function showing(v)
    if not running or view~=v or v.win.isDisposed or v.win.onStage==false or v.pane.isDisposed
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
    local pane=v.pane
    local title=v.inner:GetChild("n3")
    local r=title and bounds(title,pane) or CS.UnityEngine.Rect(4,2,pane.width*0.65,26)
    local close=v.close and bounds(v.close,pane)
    local icon=v.inner:GetChild("n8")
    local right=r.x+r.width
    if close then right=math.min(right,close.x-2) end
    if icon then right=math.min(right,bounds(icon,pane).x-2) end
    v.nameCenter=r.x+math.max(1,right-r.x)/2
    local left=close and math.min(0,close.x) or 0
    local lastX=close and math.max(pane.width,close.x+close.width) or pane.width
    -- Older saves normalize the top of the native name row, not the top
    -- of the shell. Preserve that coordinate system when restoring them.
    local y=math.max(0,r.y)
    local height=clamp(r.height,24,34)
    local nextLine=v.inner:GetChild("n11")
    if nextLine then
        local nextY=bounds(nextLine,pane).y
        if nextY>y then height=math.min(height,nextY-y) end
    end
    height=math.max(1,math.min(height,pane.height-y))
    local top=close and math.min(y,close.y) or y
    local bottom=close and math.max(y+height,close.y+close.height) or y+height
    v.header=CS.UnityEngine.Rect(left,top,lastX-left,bottom-top)
end

local tabGap=3

local function placeTab(v,parent)
    local tab=v.tab
    if not tab then return end
    -- NewNewTips scrolls its body. The title stays fully native: only the
    -- separate control in the HUD receives drag gestures.
    local anchor=v.pane:TransformRect(CS.UnityEngine.Rect(v.nameCenter,0,0,0),parent)
    local x=clamp(anchor.x-tab.width/2,0,math.max(0,parent.width-tab.width))
    local y=math.max(0,anchor.y-tab.height-tabGap)
    local point=parent:TransformRect(CS.UnityEngine.Rect(x,y,0,0),tab.parent)
    if math.abs(tab.x-point.x)>0.25 or math.abs(tab.y-point.y)>0.25 then tab:SetXY(point.x,point.y) end
end

local function position(v,remember)
    local parent=showing(v)
    if not parent or not v.tab or v.adjusting or parent.width<=0 or parent.height<=0 then return end
    local w=v.win
    local row=v.pane:TransformRect(v.header,parent)
    local rangeX=math.max(0,parent.width-row.width)
    local rangeY=math.max(0,parent.height-row.height)
    local left=math.min(0,parent.width-row.width)
    -- Previously saved y=0 put the title at the screen edge. Reserve just
    -- enough room above it for a reachable control without masking the name.
    local shellTop=v.pane:TransformRect(CS.UnityEngine.Rect(0,0,0,0),parent).y
    local top=math.min(rangeY,v.tab.height+tabGap+row.y-shellTop)
    local x,y
    if remember then
        x,y=clamp(row.x,left,left+rangeX),clamp(row.y,top,rangeY)
        saved={x=rangeX>0 and (x-left)/rangeX or (saved and saved.x or 0),
               y=rangeY>0 and y/rangeY or (saved and saved.y or 0)}
    elseif saved then
        x,y=left+saved.x*rangeX,clamp(saved.y*rangeY,top,rangeY)
    else
        x,y=row.x,math.max(top,row.y)
    end
    if math.abs(x-row.x)>0.25 or math.abs(y-row.y)>0.25 then
        v.adjusting=true
        w:SetXY(w.x+x-row.x,w.y+y-row.y)
        v.adjusting=false
    end
    placeTab(v,parent)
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
    restoreDescription(v)
    if not v.win.isDisposed then
        if v.reposition then v.win.onPositionChanged:Remove(v.reposition) end
    end
    if v.tab and not v.tab.isDisposed then v.tab:Dispose() end
end

local function attach(w,pane,inner,hud,close)
    local v={win=w,pane=pane,inner=inner,hud=hud,close=close}
    view=v
    layout(v)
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
    local host=hud or w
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
    if view and (view.win~=w or view.pane~=pane or view.inner~=inner or not view.tab or view.tab.isDisposed) then release() end
    if not view then attach(w,pane,inner,hud,close)
    else layout(view);position(view,false) end
    paintDescription(view)
end

function mod:OnEnter()
    running,nextCheck=true,nil
    if xlua and xlua.private_accessible and CS.Wnd_TipPopPanel then
        pcall(xlua.private_accessible,CS.Wnd_TipPopPanel)
    end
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
