local skip=GameMain:GetMod("ACSAuctionSkip")
local active

local function value(x)
    if type(x)=="number" then return x end
    return Lib.ToNumber(x)
end
local function field(w,name)
    local ok,v=pcall(function()return w[name] end)
    if ok and v~=nil then return v end
    if xlua and xlua.access then
        ok,v=pcall(xlua.access,w,name)
        if ok and v~=nil then return v end
    end
    ok,v=pcall(function()
        local f=w:GetType():GetField(name,CS.System.Reflection.BindingFlags.__CastFrom(52))
        return f and f:GetValue(w)
    end)
    if ok then return v end
end
local function phase(pane,key)
    local controller=pane["m_"..key] or pane:GetController(key)
    return controller and value(controller.selectedIndex)
end
local function parts(w,pane)
    if not (w and pane and w.isShowing and w.contentPane==pane) then return end
    if phase(pane,"page")~=1 then return end
    local bid=phase(pane,"bid")
    -- Index zero is also displayed between lots, after the native one-lot flag is reset.
    if bid~=1 and bid~=2 then return end
    local caption=pane.m_tradetitle or pane:GetChild("tradetitle")
    local title=caption and caption.text
    local btn=pane.m_skip or pane:GetChild("skip")
    if type(title)=="string" and title~="" and btn and btn.onClick then return title,btn,bid end
end
local function advance(t,btn)
    local w=t.window
    local level=field(w,"_SkipLevel")
    if level~=nil and value(level)>0 then t.sent=true;t.waiting=false;return true end
    local amount=value(w.nBidAdd or 0)
    -- Bid(0) would overwrite a positive bid queued in this very frame. Once the
    -- native coroutine has read it, bPlayerBid is cleared and the winner is recorded normally.
    if amount>0 and field(w,"bPlayerBid")~=false then
        t.waiting=true
        return false
    end
    t.waiting,t.sent=false,true
    btn.onClick:Call()
    return true
end
function skip:State(w,pane)
    local title,btn,bid=parts(w,pane)
    if not title then active=nil;return end
    -- The game writes the round index here even if two consecutive lots show the same item.
    if not active or active.window~=w or active.pane~=pane or active.title~=title then
        active={window=w,pane=pane,title=title}
    end
    local level=field(w,"_SkipLevel")
    if level~=nil and value(level)>0 then active.sent=true;active.waiting=false end
    if level==nil and bid~=1 then return end
    if active.waiting then advance(active,btn) end
    if not active.sent and not active.waiting then return active end
end
function skip:Skip(w,pane,token)
    if not token or token~=self:State(w,pane) then return false,"这件拍品已经切换或正在结算。" end
    local _,btn=parts(w,pane)
    if not btn then return false,"当前没有正在竞价的拍品。" end
    local done=advance(token,btn)
    return true,done and "已跳过本件的后续出价。" or "已保留刚才的加价，记账后将跳过本件。"
end
function skip:Closed(w) if not w or active and active.window==w then active=nil end end
function skip:Progress(w,pane)
    if not active or active.window~=w or active.pane~=pane then return end
    if active.waiting then return "等待出价确认" end
    if active.sent then return "本件结算中" end
end
function skip:OnLeave() active=nil end
