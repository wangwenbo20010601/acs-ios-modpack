local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("TouchRemoteCollection")
local events = GameMain:GetMod("_Event")
local selected = CS.XiaWorld.g_emEvent.SelectBuilding
local enabled = false
local elapsed = 0
local interval = 10

local function addButton(building)
    if not building or not building.IsValid or not building:IsSleeveSpace() then return end
    removeAction(building, "自动收纳")
    if building.BuildingState ~= CS.XiaWorld.g_emBuildingState.Working then return end
    local state = enabled and "已开启" or "已关闭"
    addAction(building, "自动收纳", "res/Sprs/ui/icon_hand",
        "GameMain:GetMod('TouchRemoteCollection'):Toggle(bind)",
        state .. "。点击切换，每十个游戏运行秒按游戏现有规则收纳一次。")
end

function mod:Toggle(building)
    if not building or not building.IsValid or not building:IsSleeveSpace() then return end
    enabled = not enabled
    elapsed = 0
    addButton(building)
    world:ShowMsgBox(enabled and "自动收纳已开启。" or "自动收纳已关闭。", "小乾坤界")
end

function mod:OnEnter()
    events:RegisterEvent(selected, function(_, building) addButton(building) end, self)
end

function mod:OnStep(delta)
    if not enabled or not delta or delta <= 0 then return end
    elapsed = elapsed + delta
    if elapsed < interval then return end
    elapsed = elapsed % interval
    local map = CS.XiaWorld.World.Instance.map
    if not map or not map.SpaceRing or not map.SpaceRing.CanUse then return end
    local portal = map.SpaceRing:GetFirstWorkThing()
    if portal and portal.IsValid and portal.BuildingState == CS.XiaWorld.g_emBuildingState.Working then
        map:CollectToRemoteStorage(portal.Key)
    end
end

function mod:OnSave()
    return {enabled = enabled}
end

function mod:OnLoad(data)
    enabled = type(data) == "table" and data.enabled == true
    elapsed = 0
end

function mod:NeedSyncData()
    return true
end

function mod:OnSyncSave()
    return self:OnSave()
end

function mod:OnSyncLoad(data)
    self:OnLoad(data)
end

function mod:OnLeave()
    events:UnRegisterEvent(selected, self)
    enabled = false
    elapsed = 0
end
