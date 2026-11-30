local library = GameMain:GetMod("MobilePavilion")
local capacityTarget = -99999

local function applyCapacity()
    local managerType = CS.CangJingGeMgr
    if not managerType then return "unsupported" end
    local cabinet = managerType.Instance
    if not cabinet then return "waiting" end
    local previous = cabinet.WaitMemorySize
    if type(previous) ~= "number" or previous ~= previous or math.abs(previous) == math.huge then
        return "unsupported"
    end
    if previous <= capacityTarget then return "applied" end
    cabinet.WaitMemorySize = capacityTarget
    if cabinet.WaitMemorySize == capacityTarget then return "applied" end
    return "unsupported"
end

function library:OnEnter()
    self.attemptsLeft = 8
    self.cooldown = 0
end

function library:OnStep(dt)
    if not self.attemptsLeft or self.attemptsLeft <= 0 then return end
    if self.cooldown > 0 then
        if type(dt) ~= "number" or not (dt > 0) then return end
        self.cooldown = self.cooldown - dt
        if self.cooldown > 0 then return end
    end
    self.attemptsLeft = self.attemptsLeft - 1
    local ok, result = pcall(applyCapacity)
    if ok and result == "applied" then
        self.attemptsLeft = 0
    elseif ok and result == "waiting" and self.attemptsLeft > 0 then
        self.cooldown = 2
    else
        self.attemptsLeft = 0
        print("[MobilePavilion] 本次入图未能确认藏经阁容量接口，已停止尝试。")
    end
end
