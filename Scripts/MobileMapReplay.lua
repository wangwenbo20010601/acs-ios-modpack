local replay = GameMain:GetMod("ACSMapReplay")
local title = "同图新开"
local shortcut = "ACSMapReplayShow"

-- IDs from the mobile game's Settings/World/Immortal/Constraint/Env.xml.
-- Prefer the live selector so a mod adding a terrain can supply its own name.
local groups = {
    {key="DEnv", label="地图类型", options={{"NoDEnv","平原"},{"Valley","峡谷"},{"Forest","森林"},{"Wet","湿地"},{"Battle","古代战场"},{"Desert","沙漠"},{"HighLand","高原"}}},
    {key="DMemento", label="地图奇观", options={{"NoDMemonto","无"},{"HotPot","地肺之口"},{"ColdHole","玄冰丹炉"},{"OuterWorld","异界裂缝"},{"LingShu","蕴灵树"},{"YinYang","阴阳奇石"},{"DiMu","地母石碑"}}},
    {key="DAnimal", label="初始灵兽", options={{"NoDAnimal","无"},{"Fei","蜚"},{"Lushu","鹿蜀"}}}
}

local function numeric(value)
    if type(value) == "number" then return value end
    if value ~= nil then return Lib.ToNumber(value) end
end

local function sizeText(size)
    local names = {"小","中","大"}
    local ok, name = pcall(function()
        local sizes = CS.XiaWorld.GameDefine.MAPSIZES
        for i=0,math.min(3,numeric(sizes.Length))-1 do
            if numeric(sizes[i])==size then return names[i+1] end
        end
    end)
    local dimensions = tostring(size).." × "..tostring(size)
    return ok and name and name.."（"..dimensions.."）" or dimensions
end

local function selectedName(group)
    local mgr = CS.XiaWorld.DifficultyMgr
    local ok, selector = pcall(function() return mgr.IConstraints:GetDef(group.key) end)
    local choices = {}
    if ok and selector and selector.Selector then
        for i=0,numeric(selector.Selector.Count)-1 do
            local id = selector.Selector[i]
            local option = mgr.IConstraints:GetDef(id)
            choices[#choices+1] = {id,option and option.DisplayName or id}
        end
    end
    if #choices==0 then choices = group.options end
    for _,choice in ipairs(choices) do
        if mgr.IsConstraintActive(choice[1]) then return choice[2] end
    end
    return "未记录，请核对原开局选项"
end

local function readMap()
    local engine = CS.XiaWorld
    local current = engine.World.Instance
    local map = current and current.map
    if not map then return nil,"请先载入要复用的存档，回到门派地图。" end
    local mode = current.GameMode
    if mode~=engine.g_emGameMode.Normal and mode~=engine.g_emGameMode.HardCore then
        if mode~=nil and (mode==engine.g_emGameMode.RPG or mode==engine.g_emGameMode.EditorRPG) then
            local ok,pack = pcall(function() return CS.GameWatch.Instance.RPGPack end)
            local named,name = pcall(function() return ok and pack and pack.Map end)
            if not named or type(name)~="string" or name=="" then
                named,name = pcall(function() return engine.RPGMapMgr.Instance.MapName end)
            end
            if named and type(name)=="string" and name~="" then
                local hasSource,source=pcall(function() return pack and pack.FromMod end)
                return nil,"这张图使用场景模板「"..name.."」。请在新游戏中重新选择该模板。"
                    ..(hasSource and type(source)=="string" and source~="" and " 来源模组："..source or "")
            end
            return nil,"这张图使用预制场景。新开局需重新选原模板，游戏未提供可显示的模板名。"
        end
        return nil,"请回到常规开局的门派主地图。战斗、教学和自定义场景可能使用预制地图。"
    end
    local seed, size = map.Seed, numeric(map.Size)
    if type(seed)~="string" or seed=="" or type(size)~="number" or size<=0 then
        return nil,"这张地图没有记录可复用的种子或尺寸。"
    end
    local lines = {"主地图种子　"..seed,"地图尺寸　"..sizeText(size)}
    for _,group in ipairs(groups) do
        local ok, value = pcall(selectedName,group)
        lines[#lines+1] = group.label.."　"..(ok and value or "请核对原开局选项")
    end
    local ok, setupSeed = pcall(function() return CS.GameWatch.Instance.Seed end)
    if ok and type(setupSeed)=="string" and setupSeed~="" and setupSeed~=seed then
        lines[#lines+1] = "本次游戏启动时的种子与主地图不一致，请使用上方地图记录的种子。若原图来自预制模板或地图模组，请重新选择原模板并启用原模组；单填种子无法还原模板。"
    end
    if current.NewBee then
        local named,key=pcall(function() return CS.GameWatch.Instance.LoadTeachKey end)
        lines[#lines+1] = "原档使用新手模式，请选相同的新手开局。"
            ..(named and type(key)=="string" and key~="" and " 教学标识："..key or "")
    end
    return seed,table.concat(lines,"\n")
end

function replay:Show()
    local ok,seed,details = pcall(readMap)
    if not ok or not seed then
        world:ShowMsgBox(ok and details or "此版本无法读取主地图参数，请在门派主地图重试。",title)
        return
    end
    local copied = pcall(function()
        local gui = CS.UnityEngine.GUIUtility
        if not typeof(gui) then error("Clipboard unavailable") end
        gui.systemCopyBuffer = seed
    end)
    local hint = copied and "种子已复制。请记下上方开局选项。" or "请截图或记下种子和上方开局选项。"
    world:ShowMsgBox(details.."\n\n"..hint.."回主菜单点「新游戏」，编辑「地图环境」，点「地图种子」输入原文并确认，选择相同尺寸和环境。重新选人并使用新存档名。",title)
end

-- Older releases attached this action to characters. Remove it when an old
-- character is selected, including characters restored from a previous save.
local function clearLegacyButton(_, npc)
    if npc and npc.IsValid then npc:RemoveBtnData(title) end
end

function replay:OnSetHotKey()
    return {{ID=shortcut, Name=title, Type="Mod", InitialKey1="", InitialKey2="", IgnoreCombinationkeys=""}}
end

function replay:OnHotKey(id, state)
    if id == shortcut and state == "down" then self:Show() end
end

function replay:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, clearLegacyButton, self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and type(menu.register) == "function" then
        menu:register("地图工具", title, function()
            local windows = GameMain:GetMod("Windows", true)
            local picker = windows and windows:GetWindow("ModListWindow")
            if picker and picker.window and picker.window.isShowing then picker:Hide() end
            self:Show()
        end)
    end
end

function replay:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc, self)
end
