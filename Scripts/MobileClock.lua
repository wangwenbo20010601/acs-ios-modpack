local clock = GameMain:GetMod("MobileClock")

function clock:OnInit()
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if not menu or not menu.register then return end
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
end
