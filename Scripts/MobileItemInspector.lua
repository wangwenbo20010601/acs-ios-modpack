local mod = GameMain:GetMod("ACSMobileItemInspector")
local inspectLabel, repairLabel = "杂项助手 · 查看物品", "修复物品耐久"

local function ground(item)
    return item and item.IsValid and item.ThingType == g_emThingType.Item and item.AtG
        and item.map == CS.XiaWorld.World.Instance.map and item.def
end

local function decorate(_, item)
    if not ground(item) then return end
    item:RemoveBtnData(inspectLabel)
    item:RemoveBtnData(repairLabel)
    item:AddBtnData(inspectLabel, "res/Sprs/ui/icon_hand", "GameMain:GetMod('ACSMobileItemInspector'):Inspect(bind)",
        "查看这堆物品的数据。", nil)
    if item.Hp < item.MaxHp then
        item:AddBtnData(repairLabel, "res/Sprs/ui/icon_hand", "GameMain:GetMod('ACSMobileItemInspector'):Repair(bind)",
            "把这堆物品的耐久恢复至上限。", nil)
    end
end

function mod:Inspect(item)
    if not ground(item) then world:ShowMsgBox("请重新点选地图上的物品。", inspectLabel); return end
    local details = {
        "物品　"..item:GetName(),
        "定义名　"..item.def.Name,
        "数量　"..item.Count.."　　品阶　"..item.Rate,
        string.format("耐久　%.2f / %.2f", item.Hp, item.MaxHp)
    }
    world:ShowMsgBox(table.concat(details, "\n"), inspectLabel)
end

function mod:Repair(item)
    if not ground(item) then world:ShowMsgBox("物品已离开地面。",repairLabel); return end
    local before, limit = item.Hp, item.MaxHp
    if before >= limit then world:ShowMsgBox("当前耐久已满。",repairLabel); return end
    item:AddHealth(limit-before, CS.XiaWorld.g_emDamageSource.None)
    local after = item.Hp
    decorate(nil,item)
    world:ShowMsgBox(string.format("物品耐久　%.2f → %.2f / %.2f",before,after,limit),repairLabel)
end
function mod:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectItem,decorate,self)
end
function mod:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectItem,self)
end
