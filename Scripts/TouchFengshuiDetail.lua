local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local mod = GameMain:GetMod("TouchFengshuiDetail")
local events = GameMain:GetMod("_Event")
local selected = CS.XiaWorld.g_emEvent.SelectBuilding

function mod:Inspect(building)
    if not building or not building.IsValid then return end
    local definitions = CS.XiaWorld.GameDefine
    local rows = {
        string.format("建筑风水　%s（%.2f）", definitions.FengshuiTxts[building.FengShui], building.FengShuiValue)
    }
    local room = building.AtRoom
    if room then
        rows[#rows + 1] = string.format("房间风水　%s（%.2f）", definitions.FengshuiTxts[room.FengShui], room.FengshuiValue)
        rows[#rows + 1] = string.format("房间布局　%.2f", room.LayoutValue)
        rows[#rows + 1] = room.FengshuiOut and "房间风水外泄" or "房间风水未外泄"
    else
        rows[#rows + 1] = "建筑位于室外。"
    end
    local school = CS.XiaWorld.SchoolMgr.Instance
    if school then rows[#rows + 1] = "门派风水　" .. tostring(definitions.SchoolFengshuiTxts[school.FengShui]) end
    world:ShowMsgBox(table.concat(rows, "\n"), "风水详情")
end

function mod:OnEnter()
    events:RegisterEvent(selected, function(_, building)
        if not building or not building.IsValid then return end
        removeAction(building, "风水详情")
        addAction(building, "风水详情", "res/Sprs/ui/icon_hand",
            "GameMain:GetMod('TouchFengshuiDetail'):Inspect(bind)", "查看此建筑、所在房间与门派的风水。")
    end, self)
end

function mod:OnLeave()
    events:UnRegisterEvent(selected, self)
end
