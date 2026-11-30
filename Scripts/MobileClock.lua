local clock = GameMain:GetMod("MobileClock")

local function attachMenu(self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if not menu or type(menu.register) ~= "function" or self.menu == menu then return end
    local function action(caption, speed)
        menu:register("触屏调速", caption, function()
            local game = CS.XiaWorld.MainManager.Instance
            if not game then return end
            if speed == 0 then
                game:Pause(false)
            else
                game:Play(speed, false)
            end
        end)
    end
    action("暂停", 0)
    for _, rate in ipairs({1, 5, 10, 20, 40, 60}) do
        action(tostring(rate) .. " 倍速", rate)
    end
    self.menu = menu
end

function clock:OnInit()
    attachMenu(self)
end

function clock:OnAfterLoad()
    attachMenu(self)
end
