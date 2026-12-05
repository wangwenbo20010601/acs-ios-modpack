local mod=GameMain:GetMod("ACSAuctionWindow")
local view
local active=true
local nextSearch=0
local auctionURL="ui://0xrxw6g7vt092ovt3"

local function service()
    return GameMain:GetMod("ACSAuctionSkip",true)
end
local function child(p,key)
    local direct=p["m_"..key]
    return direct or p:GetChild(key)
end
local stone="Item_LingStone"
local function number(value)
    return type(value)=="number" and value or Lib.ToNumber(value)
end
local function pageOf(pane)
    local controller=pane.m_page or (pane.GetController and pane:GetController("page"))
    return controller and number(controller.selectedIndex)
end

local function readTradeInfo(w)
    local ok,info=pcall(function() return w.playertradeinfo end)
    if ok and info~=nil then return info end
    if xlua and xlua.access then return xlua.access(w,"playertradeinfo") end
end

local function assignTradeInfo(w,info)
    local ok=pcall(function() w.playertradeinfo=info end)
    if ok and readTradeInfo(w)==info then return true end
    if xlua and xlua.access then
        xlua.access(w,"playertradeinfo",info)
        return readTradeInfo(w)==info
    end
end

local function storageCount(info,rate)
    local items=info and info.m_dicSaleInfo
    if not items then return end
    if not items:ContainsKey(rate) then return 0 end
    local group=items[rate]
    local sale=group and group:ContainsKey(stone) and group[stone]
    return sale and number(sale.StorageCount) or 0
end

local function funds(v,now)
    local w,pane=v.window,v.pane
    local page=pageOf(pane)
    if page~=0 and page~=1 then return end
    if v.fundsPage==page and now>=v.lastFunds and now-v.lastFunds<0.25 then return v.ringFunds end
    v.fundsPage,v.lastFunds,v.ringFunds=page,now,nil
    local x=CS.XiaWorld
    local state=x and x.World and x.World.Instance
    local map=state and state.map
    local ring=map and map.SpaceRing
    if not ring or (v.fundsMap and v.fundsMap~=map) then return end
    v.fundsMap=map
    local count=map:IsSpaceRingOpen() and number(ring:GetItemCount(stone)) or 0
    if not v.fundsAccess then
        v.fundsAccess=true
        if xlua and xlua.private_accessible then pcall(function() xlua.private_accessible(w:GetType()) end) end
    end
    if not v.rate then
        local def=x.ThingMgr.Instance:GetDef(x.g_emThingType.Item,stone,true)
        v.rate=def and number(def.Rate)
    end
    local rate=v.rate
    local info=rate and readTradeInfo(w)
    local included=info and storageCount(info,rate)
    if included==nil then return end
    if included~=count then
        -- The original SaleInfo settles its own StorageCount from SpaceRing.
        -- Replace only with a native snapshot that contains that real balance.
        if v.lastSnapshot and now>=v.lastSnapshot and now-v.lastSnapshot<1 then return end
        v.lastSnapshot=now
        local fresh=x.TradeMgr.Instance:GetPlayerTradeInfo()
        if storageCount(fresh,rate)~=count or not assignTradeInfo(w,fresh) then return end
        v.lastSnapshot=nil
        if page==1 then
            local money=child(pane,"lstoneleft")
            local ok,left=pcall(function() return number(w.LeftMoney) end)
            if money and ok and type(left)=="number" then
                money.text=left<0 and ("[color=#FF0000]"..left.."[/color]") or tostring(left)
            end
        end
    end
    v.ringFunds=count
    return count
end

local function showFunds(v,now)
    local count=funds(v,now)
    local source=count and count>0 and pageOf(v.pane)==1 and child(v.pane,"lstoneleft")
    local label=v.fundsLabel
    if not source or not source.visible then
        if label then label.visible=false end
        return
    end
    local x,y=source.x,source.y+source.height
    local height=math.min(16,v.pane.height-y-1)
    if height<12 then
        if label then label.visible=false end
        return
    end
    if not label then
        local gui=CS.FairyGUI
        label=gui.GTextField()
        label.name,label.touchable="ACSAuctionRingFunds",false
        label.autoSize,label.singleLine=gui.AutoSizeType.Shrink,true
        local format=label.textFormat
        format.size,format.color=12,CS.UnityEngine.Color.black
        label.textFormat=format
        v.pane:AddChild(label)
        v.fundsLabel=label
    end
    if label.x~=x or label.y~=y then label:SetXY(x,y) end
    if label.width~=source.width or label.height~=height then label:SetSize(source.width,height) end
    local caption="界内灵石 "..count
    if label.text~=caption then label.text=caption end
    label.visible=true
end

local function auctionPane(w)
    if not w or w.isDisposed or not w.isShowing then return end
    local pane=w.contentPane
    if not pane or pane.isDisposed then return end
    if pane.resourceURL==auctionURL then return pane end
    if child(pane,"skip") and child(pane,"skipall") and child(pane,"n11") and pane:GetController("bid") then return pane end
end
local function lookup()
    if view then
        local current=auctionPane(view.window)
        if current then return view.window,current end
    end
    -- HasInstance does not create a hidden window when there is no auction.
    local cls=CS.Wnd_TradeAuction
    if cls and cls.HasInstance==true then
        local w=cls.Instance
        local pane=auctionPane(w)
        if pane then return w,pane end
    end
    local root=CS.FairyGUI and CS.FairyGUI.GRoot and CS.FairyGUI.GRoot.inst
    if not root then return end
    local w=root:GetTopWindow()
    local pane=auctionPane(w)
    if pane then return w,pane end
end
local function close()
    local v=view
    if not v then return end
    view=nil
    local core=service()
    if core and core.Closed then pcall(core.Closed,core,v.window) end
    for _,obj in ipairs({v.button,v.fundsLabel}) do
        if not obj.isDisposed then pcall(function() obj:RemoveFromParent();obj:Dispose() end) end
    end
end
local function align(v)
    local src,b=v.source,v.button
    local x,y=src.xMin or src.x,src.yMin or src.y
    if b.width~=src.width or b.height~=src.height then b:SetSize(src.width,src.height) end
    if b.xMin~=x or b.yMin~=y then b.xMin=x;b.yMin=y end
end
local function notify(msg)
    if msg and world then world:ShowMsgBox(msg,"拍卖助手") end
end
local function bind(w,p,source)
    local host=source.parent or p
    local url=source.resourceURL
    local item=type(url)=="string" and url~="" and CS.FairyGUI.UIPackage.CreateObjectFromURL(url) or nil
    local b=item and item.asButton
    if not b then
        if item then item:Dispose() end
        b=CS.FairyGUI.UIPackage.CreateObjectFromURL("ui://ncbwb41mv6076").asButton
    end
    local v={window=w,pane=p,source=source,host=host,button=b}
    view=v
    b.name="ACSAuctionSkipOne"
    b.text="跳过本件"
    b.visible=false
    host:AddChild(b)
    align(v)
    b.onTouchBegin:Add(function()
        if view==v then v.started=true;v.pressed=v.shown end
    end)
    b.onClick:Add(function()
        if view~=v or not b.visible or not w.isShowing or w.contentPane~=p then return end
        local token=v.shown
        if v.started then token=v.pressed end
        v.started,v.pressed=false,nil
        if not token or token~=v.shown then return end
        local core=service()
        if not core or token~=core:State(w,p) then return end
        local ok,why=core:Skip(w,p,token)
        if ok then
            v.shown=nil
            local progress=core.Progress and core:Progress(w,p)
            b.visible=progress~=nil
            if progress then b.text=progress end
        elseif why then notify(why) end
    end)
    return v
end
local function sync(now)
    local w,p=lookup()
    local source=p and child(p,"skip")
    if view and (view.window~=w or view.pane~=p or view.source~=source or view.button.isDisposed
        or view.button.parent~=view.host or source.parent~=view.host) then close() end
    if not source then return end
    local core=service()
    if not core then close();return end
    local v=view or bind(w,p,source)
    -- Call State even while hidden. It tracks outcome pages, the inter-lot gap and accepted bids.
    local token=core:State(w,p)
    align(v)
    v.shown=token
    local progress=not token and core.Progress and core:Progress(w,p)
    v.button.text=progress or "跳过本件"
    -- Keep the overlay as a touch target until settlement. Exposing the native
    -- Bid(0) button here could cancel the user's still-pending positive bid.
    v.button.visible=token~=nil or progress~=nil
    local ok=pcall(showFunds,v,now)
    if not ok and v.fundsLabel then v.fundsLabel.visible=false end
end
function mod:OnRender()
    if not active then return end
    local clock=CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)~="number" then return end
    if not view and now<nextSearch and now>=nextSearch-0.2 then return end
    nextSearch=now+0.2
    local ok,err=pcall(sync,now)
    if not ok then
        close()
        if self.lastError~=tostring(err) then self.lastError=tostring(err);print("[ACSAuctionWindow] "..self.lastError) end
    end
end
function mod:OnEnter() active=true;nextSearch=0 end
function mod:OnLeave() active=false;nextSearch=0;close();self.lastError=nil end
function mod:OnLoad() close();nextSearch=0 end
