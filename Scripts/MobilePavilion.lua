local library = GameMain:GetMod("MobilePavilion")

function library:OnEnter()
    self.pending = true
end

function library:OnStep()
    if not self.pending then return end
    local cabinet = CS.CangJingGeMgr.Instance
    if cabinet then
        cabinet.WaitMemorySize = math.min(-99999, cabinet.WaitMemorySize)
        self.pending = false
    end
end
