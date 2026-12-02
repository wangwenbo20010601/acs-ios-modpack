local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("ACSMobileItemInspector")
local inspectLabel, repairLabel = "杂项助手 · 查看物品", "修复物品耐久"
local selected, selectionNumber = nil, 0

local function ground(item)
    return item and item.IsValid and item.ThingType == g_emThingType.Item and item.AtG
        and item.map == CS.XiaWorld.World.Instance.map
end

local function numberField(object, field)
    local value = object[field]
    if type(value) == "number" then return value end
    if type(value) == "table" or type(value) == "userdata" then
        -- Lib.ToNumber is the mobile client's JInt/JFloat conversion.
        local converted = Lib.ToNumber(value)
        if type(converted) == "number" then return converted end
    end
end

local function durability(item)
    local hp, limit = numberField(item, "Hp"), numberField(item, "MaxHp")
    if hp and limit then return hp, limit end
end

local function decorate(_, item)
    if selected ~= item then
        selected, selectionNumber = item, selectionNumber + 1
    end
    if not ground(item) then return end
    local callback = "GameMain:GetMod('ACSMobileItemInspector'):Click("..selectionNumber
    -- Clear the inspection action left on items selected with older releases.
    removeAction(item, inspectLabel)
    removeAction(item, repairLabel)
    local ok, hp, limit = pcall(durability, item)
    if ok and hp and hp < limit then
        addAction(item, repairLabel, "res/Sprs/ui/icon_hand", callback..",true)",
            "把这堆物品的耐久恢复至上限。", nil)
    end
end

local function detail(label, getter)
    local ok, value = pcall(getter)
    if ok and value ~= nil then return label.."　"..tostring(value) end
    if ok then return label.."　未能读取" end
    return label.."　未能读取（"..tostring(value).."）"
end

function mod:Inspect(item)
    if not ground(item) then world:ShowMsgBox("请重新点选地图上的物品。", inspectLabel); return end
    local ok, limit = pcall(function() return numberField(item.def, "MaxStack") end)
    local stackLimit = ok and type(limit) == "number" and tostring(limit) or "上限未能读取"
    local details = {
        detail("物品", function() return item:GetName() end),
        detail("定义名", function() return item.def.Name end),
        detail("数量", function() return numberField(item, "Count") end).." / "..stackLimit,
        detail("品阶", function() return numberField(item, "Rate") end),
        detail("耐久", function()
            local hp, limit = durability(item)
            if hp then return string.format("%.2f / %.2f", hp, limit) end
        end)
    }
    world:ShowMsgBox(table.concat(details, "\n"), inspectLabel)
end

function mod:Repair(item)
    if not ground(item) then world:ShowMsgBox("物品已离开地面。",repairLabel); return end
    local before, limit = durability(item)
    if not before then world:ShowMsgBox("无法读取当前耐久和上限，已跳过修理。",repairLabel); return end
    if before >= limit then world:ShowMsgBox("当前耐久已满。",repairLabel); return end
    item:AddHealth(limit-before, CS.XiaWorld.g_emDamageSource.None)
    local after = numberField(item, "Hp")
    decorate(nil,item)
    world:ShowMsgBox(string.format("物品耐久　%.2f → %.2f / %.2f",before,after,limit),repairLabel)
end

function mod:Click(number, repair)
    local title = repair and repairLabel or inspectLabel
    if number ~= selectionNumber or not selected then
        world:ShowMsgBox("物品选择已变化，请再次点选原物品。",title)
        return
    end
    local ok, err = pcall(repair and self.Repair or self.Inspect, self, selected)
    if not ok then
        local message = repair and "未能确认修复结果，请先查看耐久。" or "未能读取这件物品的数据。"
        world:ShowMsgBox(message.."\n"..tostring(err),title)
    end
end

function mod:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectItem,decorate,self)
end
function mod:OnLeave()
    selected, selectionNumber = nil, selectionNumber + 1
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectItem,self)
end
