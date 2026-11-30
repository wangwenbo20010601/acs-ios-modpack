local storage = GameMain:GetMod("MobileRegionStorage")
local regions = {
    "OurPlace", "DaMo", "NanHuang", "DaXueYuan", "JiangAnWoYe", "zhongyuan"
}

function storage:OnEnter()
    local manager = CS.XiaWorld.OutspreadMgr.Instance
    if not manager then return end
    for _, name in ipairs(regions) do
        local station = manager:GetRegion(name)
        if station and station.MaxStorageSize < 2000000 then
            station.MaxStorageSize = 2000000
        end
    end
end
