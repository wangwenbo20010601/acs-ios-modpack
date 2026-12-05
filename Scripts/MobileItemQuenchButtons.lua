local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("ACSMobileItemQuenchButtons")
local labels = {dao = "道淬", you = "幽淬", ling = "灵淬"}
local actions = {
    {kind = "dao", icon = "daocui01", cost = "劫灰"},
    {kind = "you", icon = "youcui01", cost = "幽珀"},
    {kind = "ling", icon = "lingcui01", cost = "灵珀"}
}
local selected, revision = nil, 0

local function onGround(item)
    return item and item.IsValid and item.ThingType == g_emThingType.Item
        and item.AtG and item.map == CS.XiaWorld.World.Instance.map
end

local function decorate(_, item)
    if selected ~= item then
        selected, revision = item, revision + 1
    end
    if not onGround(item) then return end
    for _, entry in ipairs(actions) do
        local kind = entry.kind
        local label = labels[kind]
        local action = string.format("GameMain:GetMod('ACSMobileItemQuenchButtons'):Click(%d,'%s')", revision, kind)
        removeAction(item, label)
        addAction(item, label, "res/Sprs/ui/icon_"..entry.icon, action,
            "消耗 1 个"..entry.cost.."，对一件物品进行一次"..label.."。", nil)
    end
end

local function currentTarget()
    if not onGround(selected) then return false end
    local mode = CS.XiaWorld.UILogicMode_Select.Instance
    local list = mode and mode.SelectThings
    if not list then return false end
    return Lib.ToNumber(list.Count) == 1 and list[0] == selected
end

local function showRefinedItem(original,item)
    if item==original or selected~=original or not currentTarget() or not onGround(item) then return end
    local selectMode=CS.XiaWorld.UILogicMode_Select.Instance
    local logic=CS.XiaWorld.UILogicMgr and CS.XiaWorld.UILogicMgr.Instance
    if logic and logic:GetCurMode()~=selectMode then return end
    selectMode:SelectThing(item)
    local list=selectMode.SelectThings
    if list and Lib.ToNumber(list.Count)==1 and list[0]==item then decorate(nil,item) end
end

function mod:Click(buttonRevision, kind)
    local label = labels[kind]
    if not label then return end
    local checked, current = pcall(currentTarget)
    if buttonRevision ~= revision or not checked or not current then
        world:ShowMsgBox("请重新单选要淬炼的地面物品。", label)
        return
    end
    local original=selected
    local ok, done, result, item = pcall(function()
        return GameMain:GetMod("ACSMobileItemQuench"):Apply(original, kind)
    end)
    if ok and done and item then pcall(showRefinedItem,original,item) end
    local message = ok and result or "未能确认淬炼结果，请检查物品和材料。"
    world:ShowMsgBox(message, label)
end

function mod:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectItem, decorate, self)
end

function mod:OnLeave()
    selected, revision = nil, revision + 1
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectItem, self)
end
