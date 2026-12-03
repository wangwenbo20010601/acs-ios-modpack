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
    if v.button and not v.button.isDisposed then
        pcall(function() v.button:RemoveFromParent();v.button:Dispose() end)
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
local function sync()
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
end
function mod:OnRender()
    if not active then return end
    local clock=CS.UnityEngine and CS.UnityEngine.Time
    local now=clock and clock.realtimeSinceStartup
    if type(now)~="number" then return end
    if not view and now<nextSearch and now>=nextSearch-0.2 then return end
    nextSearch=now+0.2
    local ok,err=pcall(sync)
    if not ok then
        close()
        if self.lastError~=tostring(err) then self.lastError=tostring(err);print("[ACSAuctionWindow] "..self.lastError) end
    end
end
function mod:OnEnter() active=true;nextSearch=0 end
function mod:OnLeave() active=false;nextSearch=0;close();self.lastError=nil end
function mod:OnLoad() close();nextSearch=0 end
