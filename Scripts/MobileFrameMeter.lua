local meter = GameMain:GetMod("MobileFrameMeter")

function meter:OnInit()
    self.elapsed, self.frames = 0, 0
end

function meter:OnRender()
    local window = CS.Wnd_GameMain.Instance
    if not window or not window.isShowing then return end
    if not self.label or self.label.isDisposed or self.label.parent ~= window then
        local text = CS.FairyGUI.GTextField()
        text.text = "FPS: --"
        text.touchable = false
        text:SetXY(100, 4)
        window:AddChild(text)
        self.label = text
        self.elapsed, self.frames = 0, 0
    end
    self.elapsed = self.elapsed + CS.UnityEngine.Time.unscaledDeltaTime
    self.frames = self.frames + 1
    if self.elapsed >= 0.5 then
        self.label.text = string.format("FPS: %.0f", self.frames / self.elapsed)
        self.elapsed, self.frames = 0, 0
    end
end
