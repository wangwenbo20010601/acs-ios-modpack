local nav = GameMain:GetMod("MobileNpcNavigate")
local host, button, nextCheck
local active = false

local function release()
    if button and not button.isDisposed then button:Dispose() end
    button, host = nil, nil
end

local function cycle(window)
    local map = CS.XiaWorld.World.Instance.map
    local list = map.Things:GetPlayerActiveNpcs(CS.XiaWorld.g_emNpcRaceType.Wisdom)
    local count = Lib.ToNumber(list.Count)
    local start = -1
    for i = 0, count - 1 do
        if list[i] == window.npc then start = i; break end
    end
    for step = 1, count do
        local npc = list[(start + step) % count]
        if npc and npc ~= window.npc and npc.IsValid and npc.IsAlive and not npc.IsDeath and npc.map == map then
            window:SetNpcSelect(npc)
            return
        end
    end
    world:ShowMsgBox("当前地图没有其他可切换的本门弟子。", "人物详情")
end

local function refresh()
    local window = CS.Wnd_NpcInfo and CS.Wnd_NpcInfo.Instance
    if not window or not window.isShowing or window.Open4YinTianTai or not window.npc then
        if button and not button.isDisposed then button.visible = false end
        return
    end
    local pane = window.contentPane
    if not pane or pane.isDisposed then release(); return end
    if pane ~= host or not button or button.isDisposed then
        release()
        local found, object = pcall(UIPackage.CreateObjectFromURL, "ui://ncbwb41mv6076")
        local b = found and object and object.asButton
        if not b then
            if found and object then object:Dispose() end
            b = UIPackage.CreateObject("Jai_HotkeyAdapter", "OpenButton")
            -- The adapter fallback is a 110×110 button with its label at y=80.
            -- Its source XML has no resize relations, so lay it out for this strip.
            if not b then error("未能创建下一位弟子按钮") end
            b:GetChild("background"):SetSize(100,42)
            b:GetChild("icon").visible=false
            local label=b:GetChild("title")
            label:SetXY(0,0)
            label:SetSize(100,42)
        end
        pane:AddChild(b)
        host, button = pane, b
        b.name, b.title = "ACSNextDisciple", "下一位"
        b:SetSize(100, 42)
        b.onClick:Add(function()
            if b ~= button or not active or not window.isShowing or not window.npc or window.contentPane ~= host or window.Open4YinTianTai then return end
            local ok, err = pcall(cycle, window)
            if not ok then world:ShowMsgBox("切换人物失败。\n"..tostring(err), "人物详情") end
        end)
    end
    button:SetXY(math.max(0, pane.width - button.width - 66), 6)
    button.visible = true
end

function nav:OnEnter() active, nextCheck = true, nil end
function nav:OnLeave() active = false; release() end
function nav:OnRender()
    if not active then return end
    local now = CS.UnityEngine.Time.realtimeSinceStartup
    if type(now) == "number" then
        if nextCheck and now < nextCheck and now >= nextCheck - 0.25 then return end
        nextCheck = now + 0.25
    end
    local ok, err = pcall(refresh)
    if not ok and self.lastError ~= tostring(err) then
        self.lastError = tostring(err)
        print("[MobileNpcNavigate] "..self.lastError)
    end
end
