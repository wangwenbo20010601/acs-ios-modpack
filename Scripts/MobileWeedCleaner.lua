local function addAction(thing, ...)
    return (GameMain.ACSAddAction or thing.AddBtnData)(thing, ...)
end

local function removeAction(thing, ...)
    return (GameMain.ACSRemoveAction or thing.RemoveBtnData)(thing, ...)
end

local cleaner = GameMain:GetMod("ACSWeedCleaner")
local pending
local function number(v) return type(v) == "number" and v or Lib.ToNumber(v) end
local function named(set)
    return function(t) return t.def and set[t.def.Name] end
end
local function groundItem(set)
    local match = named(set)
    return function(t) return not t.IsInRemote and not t.LockSelf and match(t) end
end
local function corpse(t)
    if not t.IsDeath or not t.IsCorpse or t.IsLingering or t.InTomb then return false end
    local hunt = GameMain:GetMod("ACSWildHunt", true)
    return not (hunt and hunt.IsActiveQuarry and hunt:IsActiveQuarry(t))
end
-- A felled tree keeps its original definition. Ling plants also inherit TreeBase,
-- so use the normal tree definitions and the state set by PlantThing.CutRemove.
local normalTree = named({TreePoplar=true,TreePine=true,TreePine_Big=true,TreePear=true,
    TreeGinkgo=true,TreeGinkgo_Big=true,Plant_Bamboo=true})
local function stump(t)
    return normalTree(t) and t.def.Plant and t.def.Plant.Kind == CS.XiaWorld.g_emPlantKind.HighPlant
        and t.PlantState == CS.XiaWorld.g_emPlantState.HarvestedDie
end
local kinds = {
    {key="weed", label="一键清除杂草", type="Plant", match=named({Grass=true, IceGrass=true, Reed=true, LongGrass=true})},
    {key="trash", label="一键清理垃圾", type="Item", match=groundItem({Item_Garbage=true, Item_DirtyWater=true, Item_GuanyinMud=true})},
    {key="feces", label="一键清理粪便", type="Item", match=groundItem({Item_Shit=true})},
    {key="meal", label="清理搞砸的饭菜", type="Item", match=groundItem({Item_HorribleMeal=true})},
    {key="corpse", label="清理非本门人类尸体", type="Npc", match=function(t)
        return corpse(t) and t.RaceDefName == "Human" and t.OCamp ~= nil and t.OCamp ~= g_emFightCamp.Player
    end},
    {key="allCorpses", label="清理所有地面尸体", type="Npc", match=corpse},
    {key="dust", label="清理地图灰尘污迹", type="CMD", match=function(t) return t:CheckCommandSingle("NeedClean", false) end},
    {key="stump", label="一键清理树桩", type="Plant", match=stump},
    {key="rock", label="一键清理小石块", type="Plant", match=named({LittleRock=true,IceLittleRock=true})}
}
local function message(text, kind) world:ShowMsgBox(text, kind and kind.label or "一键清理") end
local function matches(t, map, kind)
    return t and t.IsValid and t.map == map and t.ThingType == g_emThingType[kind.type] and t.AtG
        and not t.Hide and not map:IsInDark(number(t.Key), true) and kind.match(t)
end
local function batch()
    local job = pending
    if CS.XiaWorld.World.Instance.map ~= job.map then pending=nil; return end
    local manager = CS.XiaWorld.ThingMgr.Instance
    local last = math.min(job.index+63, #job.ids)
    for i=job.index,last do
        local obj = manager:FindThingByID(job.ids[i])
        local matched = matches(obj, job.map, job.kind)
        if matched then
            if job.kind.key == "dust" then
                -- Finish only NeedClean. A tile can also own unrelated work orders.
                matched:FinishCommand(false, false, false)
            else
                manager:RemoveThing(obj, true, true)
            end
            job.count = job.count+1
        end
        job.index = i+1
    end
    if job.index > #job.ids then
        pending = nil
        message("已清理 "..job.count.." 个。", job.kind)
    end
end
function cleaner:OnRender()
    if not pending then return end
    local ok, err = pcall(batch)
    if not ok then
        local job = pending
        pending = nil
        message("清理中止，已处理 "..(job and job.count or 0).." 个。\n"..tostring(err), job and job.kind)
    end
end
local function start(self, map, kind)
    if pending then message("正在清理，已处理 "..pending.count.." 个。", pending.kind); return end
    if CS.XiaWorld.World.Instance.map ~= map then return end
    local list = CS.XiaWorld.ThingMgr.Instance:GetThingList(g_emThingType[kind.type])
    local ids = {}
    if list then
        for i=0,number(list.Count)-1 do
            local t = list[i]
            if matches(t, map, kind) then ids[#ids+1] = number(t.ID) end
        end
    end
    if #ids == 0 then message("当前地图没有符合条件的地面目标。", kind); return end
    pending = {map=map, kind=kind, ids=ids, index=1, count=0}
    self:OnRender()
end
function cleaner:Run(key)
    local map = CS.XiaWorld.World.Instance.map
    if not map then message("请先进入门派地图。"); return end
    for _,kind in ipairs(kinds) do
        if kind.key == (key or "weed") then
            if kind.key == "allCorpses" then
                world:ShowSelectBox("清理所有地面尸体将同时清除可复活的本门尸体。", {"取消", "确认清理"}, 1, 1, function(rows)
                    if rows and number(rows.Count) == 1 and number(rows[0]) == 1 then start(self, map, kind) end
                end)
            else
                start(self, map, kind)
            end
            return
        end
    end
end
function cleaner:Choose()
    local labels = {}
    for i,kind in ipairs(kinds) do labels[i]=kind.label end
    world:ShowSelectBox("选择要清理的类别", labels, 1, 1, function(rows)
        if not rows or number(rows.Count) ~= 1 then return end
        local kind = kinds[number(rows[0])+1]
        if kind then self:Run(kind.key) end
    end)
end
local function decorate(_, npc)
    if not npc or not npc.IsValid then return end
    removeAction(npc, "一键清除杂草") -- Remove the saved shortcut from earlier versions.
    removeAction(npc, "一键清理")
    if not npc.IsDeath and npc.Camp == g_emFightCamp.Player and npc.IsSmartRace then
        addAction(npc, "一键清理", "res/Sprs/ui/icon_hand", "GameMain:GetMod('ACSWeedCleaner'):Choose()",
            "按类别直接清理杂草、树桩、小石块、垃圾、粪便、尸体或尘污。", nil)
    end
end
function cleaner:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, decorate, self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and menu.register then
        for _,kind in ipairs(kinds) do
            local key = kind.key
            menu:register("一键清理", kind.label, function() self:Run(key) end)
        end
    end
end
function cleaner:OnLeave()
    pending=nil
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc, self)
end
