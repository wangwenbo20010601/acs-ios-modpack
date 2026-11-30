local meter = GameMain:GetMod("MobileFrameMeter")

function meter:OnInit()
    self.elapsed, self.frames = 0, 0
end

local function discardLabel(self)
    local label = self.label
    self.label = nil
    if label and not label.isDisposed then label:Dispose() end
end

local function render(self)
    local window = CS.Wnd_GameMain.Instance
    if not window then return end
    if type(window.isShowing) ~= "boolean" then error("missing HUD visibility") end
    if not window.isShowing then return end
    if not self.label or self.label.isDisposed or self.label.parent ~= window then
        discardLabel(self)
        local text = CS.FairyGUI.GTextField()
        self.label = text
        text.text = "FPS: --"
        text.touchable = false
        text:SetXY(100, 4)
        window:AddChild(text)
        if text.parent ~= window then error("HUD did not attach frame meter") end
        self.elapsed, self.frames = 0, 0
    end
    self.elapsed = self.elapsed + CS.UnityEngine.Time.unscaledDeltaTime
    self.frames = self.frames + 1
    if self.elapsed >= 0.5 then
        self.label.text = string.format("FPS: %.0f", self.frames / self.elapsed)
        self.elapsed, self.frames = 0, 0
    end
end

function meter:OnRender()
    if self.disabled then return end
    if not pcall(render, self) then
        self.disabled = true
        pcall(discardLabel, self)
        print("[MobileFrameMeter] 当前界面无法显示帧率，已停用。")
    end
end
