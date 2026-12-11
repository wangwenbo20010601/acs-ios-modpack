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

local function viewport(root)
    local width,height = root.width,root.height
    local screen = CS.UnityEngine.Screen
    if screen and screen.width>0 and screen.height>0 then
        local area = screen.safeArea
        if area and area.width>0 and area.height>0 then
            local sx,sy = width/screen.width,height/screen.height
            return area.x*sx,(screen.height-area.y-area.height)*sy,area.width*sx,area.height*sy
        end
    end
    return 0,0,width,height
end

local function normalClose(window)
    if window.closeButton then return window.closeButton end
    local pane = window.contentPane
    local frame = pane and pane.GetChild and pane:GetChild("frame")
    if frame and frame.GetChild then
        return frame:GetChild("n5") or frame:GetChild("closeButton")
    end
end

local function overlaps(x,y,w,h,area,space)
    return x<area.x+area.width+space and x+w>area.x-space
        and y<area.y+area.height+space and y+h>area.y-space
end

local function escapePosition(root,window,button)
    local rect = CS.UnityEngine.Rect
    local frame = window:TransformRect(rect(0,0,window.width,window.height),root)
    local buttonBox = window:TransformRect(rect(0,0,button.width,button.height),root)
    local w,h = buttonBox.width,buttonBox.height
    local x,y,width,height = viewport(root)
    if w<=0 or h<=0 or w+8>width or h+8>height then return end
    local ok,cross = pcall(normalClose,window)
    local crossBox
    if ok and cross and cross.visible~=false then
        local read,bounds = pcall(function()
            return cross:TransformRect(rect(0,0,cross.width,cross.height),root)
        end)
        if read then crossBox=bounds end
    end
    crossBox = crossBox or {x=frame.x+frame.width-54,y=frame.y,width=54,height=44}
    local left,right = frame.x+8,frame.x+frame.width-w-8
    local near,far = left,right
    if crossBox.x+crossBox.width/2<frame.x+frame.width/2 then near,far=right,left end
    local header = frame.y+1
    -- First fit a separate strip, then use the opposite end of the header.
    local candidates = {
        {near,frame.y-h-6,true},
        {near,frame.y+frame.height+6,true},
        {frame.x-w-6,header,true},
        {frame.x+frame.width+6,header,true},
        {near,header},
        {far,header},
        {near,frame.y+frame.height-h-4},
        {far,frame.y+frame.height-h-4}
    }
    for _,candidate in ipairs(candidates) do
        local px = math.max(x+4,math.min(candidate[1],x+width-w-4))
        local py = math.max(y+4,math.min(candidate[2],y+height-h-4))
        if not overlaps(px,py,w,h,crossBox,6)
            and (not candidate[3] or not overlaps(px,py,w,h,frame,4)) then
            local localPoint = root:TransformRect(rect(px,py,0,0),window)
            return localPoint.x,localPoint.y
        end
    end
end

local function showEscape(root,window)
    if escape and (escape.window~=window or escape.button.isDisposed) then removeEscape() end
    if not window then return end
    if not escape then
        local gui = CS.FairyGUI
        local button = gui.UIPackage.CreateObject("InGame","WndBnt3").asButton
        button.name,button.title,button.tooltips = "ACSWindowEscape","强制关闭","也可双击窗口外空白处"
        button.visible=false
        button:SetSize(88,32)
        local field = button.GetTextField and button:GetTextField()
        if field and gui.AutoSizeType then
            field.autoSize,field.singleLine = gui.AutoSizeType.Shrink,true
        end
        button.onClick:Add(function()
            local _,active = top()
            if active==window then close(window) end
        end)
        window:AddChild(button)
        escape = {window=window,button=button}
    end
    local ok,x,y = pcall(escapePosition,root,window,escape.button)
    local visible=ok and x~=nil
    if visible and (x~=escape.x or y~=escape.y) then
        escape.button:SetXY(x,y)
        escape.x,escape.y = x,y
    end
    if escape.button.visible~=visible then escape.button.visible=visible end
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
    local root,window = top()
    pcall(showEscape,root,window)
end

function dismiss:OnLeave()
    unbind()
    removeEscape()
    windows = setmetatable({}, {__mode="k"})
end
