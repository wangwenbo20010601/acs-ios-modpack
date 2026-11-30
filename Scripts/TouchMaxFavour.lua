local mod = GameMain:GetMod("TouchMaxFavour")

function mod:OnEnter()
    local action = GameMain:GetMod("JianghuMgr"):GetTalkAction("TouchMaxFavour_Grant")
    function action:GetName()
        return "满好感与心防"
    end
    function action:GetDesc()
        return "将当前交流对象的江湖好感提升到 100，并打开其心防。"
    end
    function action:CheckActive(_, target)
        return target and target.IsValid and target.JiangHuSeed > 0
    end
    function action:CheckEnable(player, target)
        if not self:CheckActive(player, target) then return false end
        local person = JianghuMgr:GetKnowNpcData(target.JiangHuSeed)
        return not person or person.favour < 100 or person.HeartIsLock
    end
    function action:Action(player, target)
        if not self:CheckEnable(player, target) then return end
        local seed = target.JiangHuSeed
        local person = JianghuMgr:GetKnowNpcData(seed)
        if not person then
            JianghuMgr:AddKnowNpcData(seed)
            person = JianghuMgr:GetKnowNpcData(seed)
        end
        if not person then return end
        if person.HeartIsLock then person:UnlockHeart() end
        person.favour = math.max(person.favour, 100)
        world:ShowMsgBox("已提升当前交流对象的好感并打开心防。", "江湖交流")
    end
end
