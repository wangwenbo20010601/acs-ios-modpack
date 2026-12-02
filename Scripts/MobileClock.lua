local clock = GameMain:GetMod("MobileClock")
local rates = {1, 5, 10, 15, 20, 25, 40, 60}
local hud, nextCheck

local function caption(game)
    if game.Runing == false then return "暂停 · " .. tostring(game.gamespeed or 1) .. "×" end
    return "倍速 " .. tostring(game.gamespeed or 1) .. "×"
end

local function updateTitle(game)
    if not hud then return end
    local label=hud:GetChild("title")
    local value=caption(game)
    if label.text~=value then label.text=value end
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

local function syncHud()
    local main = CS.Wnd_GameMain.Instance
    local ui = main and main.UIInfo
    local menu = ui and (GameMain.ACSRightButton and ui or ui.m_MainMenu)
    local game = CS.XiaWorld.MainManager.Instance
    if not menu or not game then hud = nil; return end
    hud = menu:GetChild("ACSClockTouchButton")
    if not hud then
        hud = UIPackage.CreateObject("Jai_HotkeyAdapter", "OpenButton")
        if not hud then return end
        hud.name = "ACSClockTouchButton"
        hud.onClick:Add(function()
            local current = CS.XiaWorld.MainManager.Instance
            if not current then return end
            local rate = 1
            if current.Runing then
                for _, value in ipairs(rates) do
                    if value > current.gamespeed then rate = value; break end
                end
            end
            clock:SetRate(rate)
        end)
        menu:AddChild(hud)
    end
    if GameMain.ACSRightButton then GameMain.ACSRightButton(ui,hud,10) end
    updateTitle(game)
end

function clock:OnInit() attachMenu(self) end
function clock:OnAfterLoad() attachMenu(self) end
function clock:OnRender()
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if nextCheck and now and now < nextCheck and now >= nextCheck - 0.4 then return end
    nextCheck = now and now + 0.4
    attachMenu(self)
    pcall(syncHud)
end
function clock:OnLeave()
    if hud and hud.Dispose and not hud.isDisposed then hud:Dispose() end
    hud, nextCheck, self.menu = nil, nil, nil
end
