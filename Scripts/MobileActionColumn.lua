local dock = GameMain:GetMod("ACSMobileActionColumn")
local records = setmetatable({}, {__mode="k"})
local styles = setmetatable({}, {__mode="k"})
local external = {}
local slots = {}
local host, pageButton, owner, lastBound, active, nextCheck
local page,pageCount = 1,1

-- Keep the stock and connector templates inside the same hit rectangle.
-- The connector's built-in icon is its logo, shared by unrelated actions.
local function style(b,w,h,compact)
    local font = compact and 20 or math.min(24,h-8)
    if styles[b]==font and b.width==w and b.height==h then return end
    b:SetSize(w,h)
    local bg=b:GetChild("background")
    if bg then bg:SetXY(0,0); bg:SetSize(w,h) end
    local icon=b:GetChild("icon")
    if icon then icon.visible=false end
    local label=b:GetChild("title")
    local f=(label and label.asTextField) or (b.GetTextField and b:GetTextField())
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
    styles[b]=font
end

local function geometry(ui,compact)
    local h=compact and 36 or math.max(32,math.min(46,math.floor(ui.height/10)))
    local w=math.min(compact and 80 or 188,math.max(1,ui.width-16))
    local y=math.min(compact and 54 or 78,math.floor(ui.height*0.17))
    return w,h,math.max(0,ui.width-w-12),y
end

function GameMain.ACSPanelButton(ui,b,index,compact)
    local w,h,x,y=geometry(ui,compact)
    style(b,w,h,compact)
    b:SetXY(x,y+(index-1)*(h+4))
end

-- Existing HUD controls keep their own event listeners and selection guards.
function GameMain.ACSRightButton(ui,b,order)
    local old=external[b]
    if old and old.host==ui and old.order==order then return end
    external[b]={host=ui,order=order}
    local index=1
    for other,row in pairs(external) do
        if other~=b and not other.isDisposed and row.host==ui and row.order<order and other.visible then index=index+1 end
    end
    GameMain.ACSPanelButton(ui,b,index,false)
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
    if not list or Lib.ToNumber(list.Count)~=1 then return end
    local target=list[0]
    if target and target.IsValid and target.map==xw.World.Instance.map then return target end
end

local function clearButtons()
    for _,slot in ipairs(slots) do
        if not slot.button.isDisposed then slot.button:Dispose() end
    end
    if pageButton and not pageButton.isDisposed then pageButton:Dispose() end
    slots,pageButton={},nil
end

local function createButton(ui,name,tap)
    local ok,obj=pcall(UIPackage.CreateObjectFromURL,"ui://ncbwb41mv6076")
    local b=ok and obj and obj.asButton
    if not b then
        if ok and obj then obj:Dispose() end
        b=assert(UIPackage.CreateObject("Jai_HotkeyAdapter","OpenButton"))
    end
    ui:AddChild(b)
    b.name=name
    b.onClick:Add(function()
        if active and not b.isDisposed and b.visible and host==ui then tap() end
    end)
    return b
end

local function press(slot)
    local item,action=slot.owner,slot.action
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

-- Preserve action-specific art (hunting and the three quenches). Generic
-- hand and connector icons carry no extra information on the touch toolbar.
local function layoutIcon(slot)
    local b,action=slot.button,slot.action
    local id=action.icon
    local wanted=id and id~="" and id~="res/Sprs/ui/icon_hand"
    if not wanted and not slot.image then return end
    local label=b:GetTextField()
    if not label then return end
    if wanted and not slot.image then
        local loaded,img=pcall(function()
            local loader=CS.GMyLoader()
            loader.touchable=false
            loader.fill=CS.FairyGUI.FillType.Scale
            b:AddChild(loader)
            return loader
        end)
        if loaded then slot.image=img end
    end
    local icon=slot.image
    if not icon then return end
    icon.visible=not not wanted
    if not wanted then label:SetSize(b.width,b.height);label:SetXY(0,0);return end
    if icon.url~=id then icon.url=id end
    local size=math.min(26,b.height-8)
    local width=math.min(b.width-size-8,math.max(1,label.textWidth+6))
    local x=math.max(0,(b.width-size-4-width)/2)
    icon:SetSize(size,size);icon:SetXY(x,(b.height-size)/2)
    label:SetSize(width,b.height);label:SetXY(x+size+4,0)
end

local function refresh()
    local main=CS.Wnd_GameMain and CS.Wnd_GameMain.Instance
    local ui=main and main.UIInfo
    if ui~=host then clearButtons();host,owner,page=ui,nil,1 end
    if not ui or ui.isDisposed then return end
    local floating={}
    local occupied={}
    for b,row in pairs(external) do
        if b.isDisposed or row.host~=ui then external[b]=nil
        elseif b.visible then floating[#floating+1]={button=b,order=row.order};occupied[b.title or ""]=true end
    end
    table.sort(floating,function(a,b) return a.order<b.order end)
    local n=0
    for _,row in ipairs(floating) do
        n=n+1;GameMain.ACSPanelButton(ui,row.button,n,false)
    end
    local current=selected()
    if owner~=current then page,owner=1,current end
    lastBound=current
    local actions={}
    for title,entry in pairs(records[current] or {}) do
        if not occupied[title] then actions[#actions+1]=entry end
    end
    table.sort(actions,function(a,b) return a.title<b.title end)
    local _,h,_,y=geometry(ui,false)
    local available=math.max(2,math.floor((ui.height-y-12)/(h+4))-n)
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
        slot.owner,slot.action=owner,actions[(page-1)*per+i]
        local b=slot.button
        b.title,b.tooltips,b.visible=slot.action.title,slot.action.hint,true
        GameMain.ACSPanelButton(ui,b,n+i,false)
        layoutIcon(slot)
    end
    for i=used+1,#slots do slots[i].button.visible=false;slots[i].owner=nil end
    if paged then
        if not pageButton then
            pageButton=createButton(ui,"ACSActionPage",function()
                if selected()==owner then page=page+1;if page>pageCount then page=1 end; refresh() end
            end)
        end
        pageButton.title=string.format("更多  %d/%d",page,pages)
        pageButton.visible=true
        GameMain.ACSPanelButton(ui,pageButton,n+used+1,false)
    elseif pageButton then pageButton.visible=false end
end

function dock:OnEnter() active,nextCheck=true,nil end
function dock:OnLeave()
    active=false
    clearButtons()
    host,owner,lastBound,page=nil,nil,nil,1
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
