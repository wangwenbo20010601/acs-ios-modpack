local dismiss = GameMain:GetMod("ACSMobileWindowDismiss")
local windows = setmetatable({}, {__mode="k"})
local stage, held, previous, escape

function GameMain.ACSTrackWindow(window, close)
    windows[window] = {close=close}
end

function GameMain.ACSUntrackWindow(window)
    windows[window] = nil
end

local function top()
    local root = CS.FairyGUI.GRoot.inst
    local window = root and root:GetTopWindow()
    if window and not root.modalWaiting and window.isShowing and not window.isDisposed and windows[window] then
        return root,window
    end
end

local function close(window)
    local record = windows[window]
    if not record then return end
    held,previous,windows[window] = nil,nil,nil
    if record.close then pcall(record.close) end
    if not window.isDisposed and window.isShowing then window:HideImmediately() end
end

local function blank(root, window)
    local target = root.touchTarget
    return target==nil or target==root or target==root.modalLayer or target==window or target==window.contentPane
end

local function position(event)
    return event.x,event.y
end

local function begin(context)
    local root,window = top()
    local event = context.inputEvent
    if not window or not event or event.button~=0 or stage.touchCount>1 or not blank(root,window) then
        held,previous = nil,nil
        return
    end
    local x,y = position(event)
    held = {window=window,id=event.touchId,x=x,y=y,time=CS.UnityEngine.Time.realtimeSinceStartup}
end

local function distance(x,y,other)
    return (x-other.x)^2+(y-other.y)^2
end

local function finish(context)
    local start = held
    held = nil
    local root,window = top()
    local event = context.inputEvent
    if not start or not window or start.window~=window or not event
        or event.touchId~=start.id or stage.touchCount>1 or not blank(root,window) then
        previous = nil
        return
    end
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    local x,y = position(event)
    if now<start.time or now-start.time>0.35 or distance(x,y,start)>15^2 then
        previous = nil
        return
    end
    if previous and previous.window==window and now>=previous.time and now-previous.time<=0.38
        and distance(x,y,previous)<=30^2 then
        stage:CancelClick(event.touchId)
        context:StopPropagation()
        close(window)
        return
    end
    previous = {window=window,x=x,y=y,time=now}
end

local function removeEscape()
    if escape and not escape.button.isDisposed then escape.button:Dispose() end
    escape = nil
end

local function showEscape(window)
    if escape and (escape.window~=window or escape.button.isDisposed) then removeEscape() end
    if not window then return end
    if not escape then
        local gui = CS.FairyGUI
        local button = gui.UIPackage.CreateObject("InGame","WndBnt3").asButton
        button.name,button.title,button.tooltips = "ACSWindowEscape","强制关闭","也可双击窗口外空白处"
        button:SetSize(86,32)
        local text = button.GetTextField and button:GetTextField()
        if text and gui.AutoSizeType then text.autoSize = gui.AutoSizeType.Shrink end
        button.onClick:Add(function()
            local _,active = top()
            if active==window then close(window) end
        end)
        window:AddChild(button)
        escape = {window=window,button=button}
    end
    local x,y = math.max(2,window.width-118),window.y>=34 and -33 or 6
    if x~=escape.x or y~=escape.y then
        escape.button:SetXY(x,y)
        escape.x,escape.y = x,y
    end
end

local function unbind()
    if stage then
        pcall(function() stage.onTouchBegin:RemoveCapture(begin) end)
        pcall(function() stage.onTouchEnd:RemoveCapture(finish) end)
    end
    stage,held,previous = nil,nil,nil
end

local function bind()
    local cls = CS.FairyGUI.Stage
    local current = cls and cls.inst
    if stage~=current then
        unbind()
        if current then
            stage = current
            local installed = pcall(function()
                current.onTouchBegin:AddCapture(begin)
                current.onTouchEnd:AddCapture(finish)
            end)
            if not installed then unbind() end
        end
    end
end

function dismiss:OnRender()
    pcall(bind)
    local _,window = top()
    pcall(showEscape,window)
end

function dismiss:OnLeave()
    unbind()
    removeEscape()
    windows = setmetatable({}, {__mode="k"})
end
