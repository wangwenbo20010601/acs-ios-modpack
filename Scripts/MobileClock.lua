local clock = GameMain:GetMod("MobileClock")
local rates = {1, 5, 10, 15, 20, 25, 40, 60}
local binding, nextCheck, nextSearch

local function updateTitle(game)
    if not binding or binding.widget.isDisposed or binding.label.isDisposed then return end
    local value = "×" .. string.format("%g", game.gamespeed)
    if binding.label.text ~= value then binding.label.text = value end
end

local function apply(rate)
    local windows = GameMain:GetMod("Windows", true)
    local adapter = windows and windows:GetWindow("ModListWindow")
    if adapter and adapter.window and adapter.window.isShowing then adapter:Hide() end
    local game = CS.XiaWorld.MainManager.Instance
    if not game then error("请先进入门派地图。") end
    if rate == 0 then
        game:Pause(false)
    elseif (game.syspause or 0) > 0 then
        -- Play ignores a player request during a system pause. The native
        -- ChangeSpeed stores the choice for the game's own resumption.
        game:ChangeSpeed(rate)
    else
        game:Play(rate, false)
    end
    if rate > 0 and game.gamespeed ~= nil and game.gamespeed ~= rate then
        error("游戏当前仍为 " .. tostring(game.gamespeed) .. " 倍。")
    end
    if rate == 0 and game.Runing == true then error("游戏仍在运行。") end
    updateTitle(game)
end

function clock:SetRate(rate)
    local ok, err = pcall(apply, rate)
    if not ok then world:ShowMsgBox(tostring(err), "触屏调速") end
    return ok
end

local function attachMenu(self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if not menu or type(menu.register) ~= "function" or self.menu == menu then return end
    menu:register("触屏调速", "暂停", function() self:SetRate(0) end)
    for _, rate in ipairs(rates) do
        menu:register("触屏调速", tostring(rate) .. " 倍速", function() self:SetRate(rate) end)
    end
    self.menu = menu
end

local function unbind()
    if binding and not binding.widget.isDisposed then
        binding.widget.onClick:RemoveCapture(binding.click)
    end
    binding = nil
end

local function rateLabel(text)
    if type(text) ~= "string" then return false end
    local s = text:gsub("%s+", ""):lower():gsub("×", "x")
    return s:match("^x%d+%.?%d*$") or s:match("^%d+%.?%d*x$")
end

-- The mobile HUD shows a numeric speed control directly above play/pause.
-- Generated field names can differ between UI packages. Restrict discovery to a
-- small control in that corner; prices, stack counts and the PC speed list are
-- not valid targets. Prefer the native button over a nested title component.
local function findControl(ui, node, parent, button)
    if not node.visible or node.isDisposed then return end
    button = node.asButton or button
    local label = node.asTextField
    if label and rateLabel(label.text) then
        local widget = button or parent
        if not widget or widget == ui or not widget.touchable or widget.width <= 0 or widget.height <= 0 then return end
        local r = widget:TransformRect(CS.UnityEngine.Rect(0,0,widget.width,widget.height), ui)
        local x,y = r.x+r.width/2, r.y+r.height/2
        if x >= ui.width*0.58 and y >= ui.height*0.52 and r.width < ui.width*0.18 and r.height < ui.height*0.16 then
            return widget,label
        end
    end
    local component = node.asCom
    if component then
        for i=0, component.numChildren-1 do
            local w,l = findControl(ui,component:GetChildAt(i),component,button)
            if w then return w,l end
        end
    end
end

local function syncHud(now)
    local main = CS.Wnd_GameMain.Instance
    local ui = main and main.UIInfo
    local game = CS.XiaWorld.MainManager.Instance
    if binding and (binding.ui ~= ui or binding.widget.isDisposed or binding.label.isDisposed
        or not ui:IsAncestorOf(binding.label)) then unbind(); nextSearch=nil end
    if not ui or not game or ui.isDisposed then return end
    if not binding then
        if nextSearch and now >= nextSearch-2 and now < nextSearch then return end
        nextSearch=now+2
        local widget,label=findControl(ui,ui)
        if not widget then return end
        local function click(event)
            if not binding or binding.widget ~= widget then return end
            local current=CS.XiaWorld.MainManager.Instance
            if not current or current.gamespeed < 5 then return end
            event:StopPropagation()
            local rate=current.gamespeed
            clock:SetRate(rate < 15 and 15 or rate < 25 and 25 or 1)
        end
        widget.onClick:AddCapture(click)
        binding={ui=ui,widget=widget,label=label,click=click}
    end
    updateTitle(game)
end

function clock:OnInit() attachMenu(self) end
function clock:OnAfterLoad() attachMenu(self) end
function clock:OnRender()
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if nextCheck and now and now < nextCheck and now >= nextCheck - 0.4 then return end
    nextCheck = now and now + 0.4
    attachMenu(self)
    local ok, why = pcall(syncHud,now)
    if not ok and self.lastError ~= tostring(why) then
        self.lastError=tostring(why)
        print("[MobileClock] "..self.lastError)
    end
end
function clock:OnLeave()
    unbind()
    nextCheck, nextSearch, self.menu = nil, nil, nil
end
