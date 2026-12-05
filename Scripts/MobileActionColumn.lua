local dock = GameMain:GetMod("ACSMobileActionColumn")
local records = setmetatable({}, {__mode="k"})
local styles = setmetatable({}, {__mode="k"})
local external = {}
local captions = setmetatable({}, {__mode="k"})
local slots = {}
local host, pageButton, owner, lastBound, active, nextCheck
local page,pageCount = 1,1
local emptySince
local refresh
local multiMerge={title="合并同类",hint="把框选物品合入你选择的目标堆。"}

-- Keep the stock and connector templates inside the same hit rectangle.
-- The connector's built-in icon is its logo, shared by unrelated actions.
local function style(b,w,h,compact)
    local font = compact and 18 or math.min(21,h-8)
    local prev=styles[b]
    if prev and prev.font==font and prev.w==w and prev.h==h then return end
    if b.width~=w or b.height~=h then b:SetSize(w,h) end
    local bg=b:GetChild("background") or b:GetChild("n6")
    if bg then bg:SetXY(0,0); bg:SetSize(w,h) end
    local icon=b:GetChild("icon")
    if icon then icon.visible=false end
    local label=b:GetChild("title")
    local f=captions[b] or (label and label.asTextField) or (b.GetTextField and b:GetTextField())
    if f then
        f.autoSize=CS.FairyGUI.AutoSizeType.Shrink
        f.singleLine=true
        f.align=CS.FairyGUI.AlignType.Center
        f.verticalAlign=CS.FairyGUI.VertAlignType.Middle
        local format=f.textFormat
        format.size=font
        f.textFormat=format
        f:SetXY(0,0)
        f:SetSize(w,h)
    end
    styles[b]={font=font,w=w,h=h}
end

local function geometry(ui,compact)
    local h=compact and 32 or math.max(30,math.min(38,math.floor(ui.height*0.092)))
    local w=math.min(compact and 72 or 150,math.max(1,math.floor(ui.width*0.22)))
    local y=math.min(compact and 54 or 78,math.floor(ui.height*0.17))
    return w,h,math.max(0,ui.width-w-12),y
end

function GameMain.ACSPanelButton(ui,b,index,compact)
    local w,h,x,y=geometry(ui,compact)
    style(b,w,h,compact)
    y=y+(index-1)*(h+4)
    if b.x~=x or b.y~=y then b:SetXY(x,y) end
end

-- Existing HUD controls keep their own event listeners and selection guards.
function GameMain.ACSRightButton(ui,b,order)
    local old=external[b]
    if old and old.host==ui and old.order==order then return end
    external[b]={host=ui,order=order}
    if active then refresh() end
end

function GameMain.ACSAddAction(obj,title,icon,command,hint)
    lastBound=obj -- Keep the native userdata alive until the next selection poll.
    local entries=records[obj]
    if not entries then entries={}; records[obj]=entries end
    entries[title]={title=title,command=command,hint=hint,icon=icon}
end

function GameMain.ACSRemoveAction(obj,title)
    if records[obj] then records[obj][title]=nil end
    obj:RemoveBtnData(title)
end

local function selected()
    local xw=CS.XiaWorld
    local selector=xw.UILogicMode_Select and xw.UILogicMode_Select.Instance
    if not selector then return end
    local logic=xw.UILogicMgr and xw.UILogicMgr.Instance
    if logic and logic:GetCurMode()~=selector then return end
    local list=selector.SelectThings
    if not list then return end
    local count=Lib.ToNumber(list.Count)
    if count==0 then return nil,true end
    if count>1 then return nil,false,list end
    local target=list[0]
    if target and target.IsValid and target.map==xw.World.Instance.map then return target end
end

local function stackMover(selection)
    if not selection then return end
    local mod=GameMain:GetMod("TouchStackMove",true)
    local xw=CS.XiaWorld
    if not mod or not mod.Run or not xw.g_emThingType then return end
    local map=xw.World.Instance.map
    local items=0
    for i=0,Lib.ToNumber(selection.Count)-1 do
        local t=selection[i]
        if t and t.IsValid and t.AtG and t.map==map and t.ThingType==xw.g_emThingType.Item then
            items=items+1
            if items==2 then return mod end
        end
    end
end

local function clearButtons()
    for _,slot in ipairs(slots) do
        if not slot.button.isDisposed then slot.button:Dispose() end
    end
    if pageButton and not pageButton.isDisposed then pageButton:Dispose() end
    slots,pageButton={},nil
end

local function createButton(ui,name,tap)
    local b=UIPackage.CreateObject("InGame","WndBnt3_Freesize").asButton
    -- Give the caption its own rectangle: the packaged button's controller
    -- and title relations can move its authored label during a refresh.
    local stock=b:GetTextField()
    local text=CS.FairyGUI.GTextField()
    if stock then text.textFormat=stock.textFormat;stock.visible=false end
    text.touchable=false
    b:AddChild(text)
    captions[b]=text
    b.name=name
    b.visible=false
    ui:AddChild(b)
    b.onClick:Add(function()
        if active and not b.isDisposed and b.visible and host==ui then tap() end
    end)
    return b
end

local function press(slot)
    local item,action=slot.owner,slot.action
    if action==multiMerge then
        local _,_,selection=selected()
        if selection~=slot.selection then return end
        local mod=stackMover(selection)
        if mod then mod:Run("merge") end
        return
    end
    if not item or not action or selected()~=item then return end
    action=records[item] and records[item][action.title]
    if not action then return end
    local f,why=load("return function(bind) "..action.command.." end","@ACSItemAction","t")
    if f then
        local ok,err=pcall(f(),item)
        if ok then return end
        why=err
    end
    world:ShowMsgBox(tostring(why),action.title)
end

local function showAction(slot,w,h)
    local b,action=slot.button,slot.action
    -- Layout uses the available button width. Shrink-mode textWidth is
    -- affected by the previous frame's rectangle and cannot drive that width.
    if slot.title==action.title and slot.icon==action.icon and slot.hint==action.hint
        and slot.width==w and slot.height==h then return end
    local label=captions[b]
    local hasArt=action.icon and action.icon~="" and action.icon~="res/Sprs/ui/icon_hand"
    if hasArt and not slot.image then
        local ok,img=pcall(function()
            local loader=CS.GMyLoader()
            loader.touchable=false
            loader.fill=CS.FairyGUI.FillType.Scale
            b:AddChild(loader)
            return loader
        end)
        if ok then slot.image=img end
    end
    local left=6
    local image=slot.image
    if image then
        image.visible=not not hasArt
        if hasArt then
            if image.url~=action.icon then image.url=action.icon end
            local size=math.min(22,h-8)
            image:SetSize(size,size)
            image:SetXY(left,math.floor((h-size)/2))
            left=left+size+4
        end
    end
    label:SetXY(left,0)
    label:SetSize(math.max(1,w-left-6),h)
    label.text=action.title
    if slot.hint~=action.hint then b.tooltips=action.hint end
    slot.title,slot.icon,slot.hint=action.title,action.icon,action.hint
    slot.width,slot.height=w,h
end

refresh=function()
    local main=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local ui=main and main.UIInfo
    if ui~=host then clearButtons();host,owner,page,emptySince=ui,nil,1,nil end
    if not ui or ui.isDisposed then return end
    local floating={}
    local occupied={}
    for b,row in pairs(external) do
        if b.isDisposed or row.host~=ui then external[b]=nil
        elseif b.visible then floating[#floating+1]={button=b,order=row.order};occupied[b.title or ""]=true end
    end
    table.sort(floating,function(a,b) return a.order<b.order end)
    -- Room, storage and stack controls follow the stable object rows.
    local n,trailing=0,#floating
    local current,empty,selection=selected()
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if empty and owner and owner.IsValid and owner.map==CS.XiaWorld.World.Instance.map and type(now)=="number" then
        emptySince=emptySince or now
        if now>=emptySince and now-emptySince<0.18 then current=owner end
    else emptySince=nil end
    if owner~=current then page,owner=1,current end
    lastBound=current
    local actions={}
    for title,entry in pairs(records[current] or {}) do
        if not occupied[title] then actions[#actions+1]=entry end
    end
    if stackMover(selection) then actions[#actions+1]=multiMerge end
    table.sort(actions,function(a,b) return a.title<b.title end)
    local _,h,_,y=geometry(ui,false)
    local available=math.max(2,math.floor((ui.height-y-12)/(h+4))-n-trailing)
    local paged=#actions>available
    local per=paged and available-1 or available
    local pages=math.max(1,math.ceil(#actions/per))
    pageCount=pages
    page=math.min(page,pages)
    local used=math.min(per,#actions-(page-1)*per)
    for i=1,used do
        local slot=slots[i]
        if not slot then
            slot={};slots[i]=slot
            slot.button=createButton(ui,"ACSContextAction"..i,function()press(slot)end)
        end
        slot.owner,slot.action,slot.selection=owner,actions[(page-1)*per+i],selection
        local b=slot.button
        GameMain.ACSPanelButton(ui,b,n+i,false)
        showAction(slot,b.width,b.height)
        if not b.visible then b.visible=true end
    end
    for i=used+1,#slots do slots[i].button.visible=false;slots[i].owner=nil end
    n=n+used
    if paged then
        if not pageButton then
            pageButton=createButton(ui,"ACSActionPage",function()
                if selected()==owner then page=page+1;if page>pageCount then page=1 end; refresh() end
            end)
        end
        n=n+1
        GameMain.ACSPanelButton(ui,pageButton,n,false)
        local label=captions[pageButton]
        local title=string.format("更多  %d/%d",page,pages)
        if label.text~=title then label.text=title end
        pageButton.visible=true
    elseif pageButton then pageButton.visible=false end
    for _,row in ipairs(floating) do
        n=n+1;GameMain.ACSPanelButton(ui,row.button,n,false)
    end
end

function dock:OnEnter() active,nextCheck=true,nil end
function dock:OnLeave()
    active=false
    clearButtons()
    host,owner,lastBound,page,emptySince=nil,nil,nil,1,nil
    records=setmetatable({}, {__mode="k"})
    external={}
end
function dock:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if type(now)=="number" then
        if nextCheck and now>=nextCheck-0.12 and now<nextCheck then return end
        nextCheck=now+0.12
    end
    local ok,err=pcall(refresh)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err);print("[ACSMobileActionColumn] "..self.lastError)
    end
end
