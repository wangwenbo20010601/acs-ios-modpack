local mod=GameMain:GetMod("ACSTradeBalance")
local title="一键配平灵石"
local stone="Item_LingStone"
local view
local nextScan=0
local active=true

local function num(value) return type(value)=="number" and value or Lib.ToNumber(value) end
local function value(price) return price and num(price.Value) or 0 end
local function child(pane,name) return pane["m_"..name] or pane:GetChild(name) end
local function enable(obj)
    if xlua and xlua.private_accessible then
        local t=obj:GetType()
        xlua.private_accessible(t)
        if t.BaseType then xlua.private_accessible(t.BaseType) end
    end
end

local function tradeOpen(window)
    if window.locktradeitem then return false end
    if window.schooldata then return true end
    local ok,running=pcall(function()
        local parser=window._parser
        return parser and num(parser.T)==2 and window.tradeSaleInfo~=nil
    end)
    return ok and running
end

local function currency(tree,buy)
    for i=0,num(tree.numChildren)-1 do
        local node=tree:GetChildAt(i)
        if node.isFolder then
            local result=currency(node,buy)
            if result then return result end
        elseif node.data3~="fail" then
            if node.data2==stone then return node end
            if buy and num(node.ndata)==0 then
                local item=buy:GetTradeItem(node)
                if item and item.ItemName==stone then return node end
            end
        end
    end
end

local function nativeRingCount(list,item)
    -- The game aggregates ring stock in SaleInfo and debits it in CostItem.
    -- Use that same counted stock, without a second charge or withdrawal.
    local ok,count=pcall(function()
        local byRate=list.m_dicSaleInfo
        if not byRate then return end
        local found,rows=byRate:TryGetValue(item.Rate)
        if not found then return 0 end
        local exists,info=rows:TryGetValue(stone)
        return exists and num(info.StorageCount) or 0
    end)
    return ok and count or nil
end

local function liveRingCount()
    local ok,count=pcall(function()
        local service=GameMain:GetMod("TouchRemoteCollection",true)
        local state=CS.XiaWorld.World.Instance
        if service and service.Count and state and state.map then return service:Count(state.map,stone) end
    end)
    return ok and count or nil
end

function mod:Balance(window)
    enable(window)
    if not tradeOpen(window) then return "当前交易暂不可配平。" end
    local buy,sale=window.buyList,window.saleList
    enable(buy)
    enable(sale)
    if num(buy.treeNode2Remove.Count)>0 or num(sale.treeNode2Remove.Count)>0 then
        return "物品仍在加入交易栏，请稍后再点。"
    end
    local function difference() return value(window:GetLeftSelectValue())-value(window:GetRightSelectValue()) end
    local before=difference()
    if before==0 then return "双方当前价值已相等。" end
    local paying=before>0
    local list=paying and sale or buy
    local side=paying and "我方" or "对方"
    local function remaining() return paying and difference() or -difference() end
    local from=paying and sale.rightTree or buy.leftTree
    local node=currency(from.root,not paying and buy or nil)
    if not node then return side.."没有可加入的灵石，差额 "..math.abs(before).."。" end
    local selected=list:GetSelect()
    local item=paying and sale:TNode2NodeData(node) or buy:GetTradeItem(node)
    local ringNote=""
    if paying then
        local included=nativeRingCount(sale,item)
        local live=liveRingCount()
        if included and live and included~=live then
            return "小乾坤界灵石库存与交易清单不一致，请关闭并重新打开交易窗口。"
        end
        if included and included>0 then ringNote="我方可用灵石含小乾坤界 "..included.." 块。" end
    end
    local previous=num(list:GetCount(item))
    local available=math.max(0,num(list:GetCopyNodeMaxCount(node))-previous)
    if available==0 then return side.."可用灵石已全部加入，仍差 "..math.abs(before).."。"..ringNote end
    assert(list:IsCopyNode(node),"游戏未把灵石识别为可叠加货币")
    local amount=0
    local function set(n)
        if n==amount then return remaining() end
        list:ToSelect(node,selected,n-amount)
        amount=num(list:GetCount(item))-previous
        return remaining()
    end
    local ok,delta=pcall(function()
        local target=math.min(math.abs(before),available)
        local rem=set(target)
        if rem==0 or (rem>0 and target==available) then return rem end
        -- The native trade totals include modifiers and rounding. When one
        -- stone is worth a different amount, use the game's own totals.
        local low,high=0,target
        if rem>0 then
            low,high=target,available
            rem=set(high)
            if rem>0 then return rem end
        end
        while high-low>1 do
            local mid=math.floor((low+high)/2)
            if set(mid)>0 then low=mid else high=mid end
        end
        local highDelta=set(high)
        if highDelta==0 then return 0 end
        -- With indivisible stones, avoid asking for too much change.
        if not paying then return set(low) end
        return highDelta
    end)
    if not ok then
        pcall(function()
            amount=num(list:GetCount(item))-previous
            set(0)
        end)
    end
    list:ValueChange()
    if not ok then error(delta) end
    if delta==0 then return side.."已加入 "..amount.." 块灵石，双方已配平。"..ringNote end
    if delta>0 and amount==available then
        return side.."灵石不足，已加入全部可用的 "..amount.." 块，仍差 "..delta.."。"..ringNote
    end
    return side.."已加入 "..amount.." 块灵石，当前价差 "..math.abs(delta).."。"..ringNote
end

local function close()
    local old=view
    view=nil
    if old and not old.button.isDisposed then
        old.button:RemoveFromParent()
        old.button:Dispose()
    end
end

local function position(button,pane)
    local frame=child(pane,"frame")
    local header=frame and frame.asCom and child(frame.asCom,"title")
    local top=header and (frame.y+header.y+header.height+3) or 152
    local x=math.floor((pane.width-button.width)/2)
    if button.x~=x or button.y~=top then button:SetXY(x,top) end
end

local function sync()
    local x=CS.Wnd_SchoolTrade
    local window=x and x.HasInstance==true and x.Instance
    if not window then
        local root=CS.FairyGUI.GRoot.inst
        local top=root and root:GetTopWindow()
        local pane=top and top.contentPane
        if pane and pane.resourceURL=="ui://0xrxw6g7qgvy2ovso" then window=top end
    end
    local pane=window and window.isShowing and window.contentPane or nil
    if view and (view.window~=window or view.pane~=pane or view.button.isDisposed) then close() end
    if not pane or pane.isDisposed then return end
    if not view then enable(window) end
    local state=pane:GetController("state")
    local visible=tradeOpen(window) and (not state or num(state.selectedIndex)==0)
    if not view and visible then
        local gui=CS.FairyGUI
        -- The trade window uses this resizable skin for its own action buttons.
        -- The gap between the two totals must contain the visible background as well as the hit box.
        local button=gui.UIPackage.CreateObject("InGame","WndBnt3_Freesize").asButton
        button.name="ACSTradeBalance"
        button.title="配平灵石"
        button.tooltips="用交易清单的灵石配平，包含游戏已计入的小乾坤界灵石。"
        button:SetSize(104,28)
        local background=button:GetChild("n6")
        if background then background:SetXY(0,0);background:SetSize(button.width,button.height) end
        local caption=button:GetTextField()
        if caption then
            local format=caption.textFormat
            format.size=17
            caption.textFormat=format
            caption:SetXY(2,0)
            caption:SetSize(button.width-4,button.height)
            caption.autoSize=gui.AutoSizeType.Shrink
            caption.align,caption.verticalAlign=gui.AlignType.Center,gui.VertAlignType.Middle
        end
        pane:AddChild(button)
        view={window=window,pane=pane,button=button}
        button.onClick:Add(function()
            if not view or view.button~=button or not button.visible or not window.isShowing or window.contentPane~=pane then return end
            local ok,result=pcall(mod.Balance,mod,window)
            if not ok then print("[ACSTradeBalance] "..tostring(result)) end
            world:ShowMsgBox(ok and result or "本次交易未能配平，请检查灵石和交易选项。",title)
        end)
    end
    if view then
        position(view.button,pane)
        view.button.visible=visible
    end
end

function mod:OnRender()
    if not active then return end
    local now=CS.UnityEngine.Time.realtimeSinceStartup
    if type(now)~="number" or (now<nextScan and now>=nextScan-0.2) then return end
    nextScan=now+0.2
    local ok,err=pcall(sync)
    if not ok and self.lastError~=tostring(err) then
        self.lastError=tostring(err)
        close()
        print("[ACSTradeBalance] "..self.lastError)
    end
end
function mod:OnEnter() active=true;nextScan=0 end
function mod:OnLeave() active=false;close();self.lastError=nil end
function mod:OnLoad() close();nextScan=0 end
