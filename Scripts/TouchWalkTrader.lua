local mod = GameMain:GetMod("TouchWalkTrader")
local original
local spiritStone
local state

function mod:OnEnter()
    if original then return end
    local settings = CS.XiaWorld.WalkTraderData
    local manager = CS.XiaWorld.TradeMgr.Instance
    if not manager then return end
    local walker = manager:GetWalkTradeDef("wt")
    if not walker or not walker.WalkGoods then return end
    for i = 0, walker.WalkGoods.Count - 1 do
        local row = walker.WalkGoods[i]
        if row.Item == "Item_LingStone" then
            spiritStone = row
            break
        end
    end
    if not spiritStone then return end
    original = {
        minDays = settings.NextComeDay_Min, maxDays = settings.NextComeDay_Max,
        minStones = spiritStone.MinCount, maxStones = spiritStone.MaxCount
    }
    state = settings
    state.NextComeDay_Max = 15
    state.NextComeDay_Min = 10
    spiritStone.MaxCount = 50000
    spiritStone.MinCount = 20000
end

function mod:OnAfterLoad()
    self:OnEnter()
end

function mod:OnLeave()
    if not original then return end
    if state.NextComeDay_Min == 10 then state.NextComeDay_Min = original.minDays end
    if state.NextComeDay_Max == 15 then state.NextComeDay_Max = original.maxDays end
    if spiritStone.MinCount == 20000 then spiritStone.MinCount = original.minStones end
    if spiritStone.MaxCount == 50000 then spiritStone.MaxCount = original.maxStones end
    original, spiritStone, state = nil, nil, nil
end
