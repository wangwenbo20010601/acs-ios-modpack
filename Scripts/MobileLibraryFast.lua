local fast = GameMain:GetMod("ACSFastLibrary")
local title = "快速查阅馆藏"
local library = GameMain:GetMod("ACSMobileLibrary")

local function number(value)
    return type(value) == "number" and value or Lib.ToNumber(value)
end

local function read(manager, id)
    local data = manager:GetSysEsoterica(id, true)
    local definition = data and manager:GetEsotericaTemplate(data.TID)
    if data and definition then return data, definition end
end

local function description(definition, data)
    local text = definition.Desc
    if type(text) ~= "string" then text = "" end
    local generated, effect = pcall(function() return definition:GetEffectDesc(data, nil) end)
    if not generated then return text end
    if type(effect) == "string" and effect ~= "" then
        local gd = CS.XiaWorld.GameDefine
        local ok, formatted = pcall(function() return gd.GetFixedStory(nil, effect, nil, nil, nil) end)
        if ok and type(formatted) == "string" then effect = formatted end
        if text ~= "" then return text .. "\n" .. effect end
        return effect
    end
    return text
end

local function contains(set, value)
    return set and set:Contains(value) == true
end

local function empty(set)
    return not set or number(set.Count) == 0
end

local function passes(data, definition, id, f)
    if f.onlyLearn and not f.onlyLearn(id) then return false end
    if f.favorites and not contains(f.favorites, id) then return false end
    if not empty(f.elements) and not contains(f.elements, data.Element) then return false end

    local types = CS.XiaWorld.g_emEsotericaType
    local kinds = CS.XiaWorld.g_emEsotericaUnitKind
    local fightOnly = data.Type == types.Skill and not contains(f.types, types.Skill)
        and contains(f.kinds, kinds.FightSkill)
    if f.types and (not empty(f.types) or not empty(f.kinds)) and not contains(f.types, data.Type)
        and not (data.Type == types.None and contains(f.types, types.Art)) and not fightOnly then
        return false
    end
    if fightOnly then return not definition.IsSysEsoterica and definition.Kind == kinds.FightSkill end
    return true
end

function fast:Filter(source, filter)
    local needle = (filter.query or ""):lower()
    local result, seen = {}, {}
    local manager = CS.XiaWorld.EsotericaMgr.Instance
    local it = source and source:GetEnumerator()
    if not it then return result end
    while it:MoveNext() do
        local id = it.Current
        if not seen[id] then
            seen[id] = true
            local data, definition = read(manager, id)
            if data and passes(data, definition, id, filter) then
                local label = data.DisplayName or id
                if needle == "" or label:lower():find(needle, 1, true)
                    or description(definition, data):lower():find(needle, 1, true) then
                    result[#result + 1] = {id=id,label=label,data=data,definition=definition}
                end
            end
        end
    end
    return result
end

function fast:RefreshNative(win)
    -- Only invoked by this pack's own category button. Keep another mod's
    -- accelerators and data independent, and use stock on unsupported builds.
    if not (xlua and xlua.access) then return false end
    local ok, result = pcall(function()
        local access = xlua.access
        local ui = assert(access(win, "UIInfo"))
        local controller = assert(ui.m_F and ui.m_F.m_title)
        local bookList = assert(ui.m_elist)
        local shown = assert(access(win, "showesoshowlist"))
        local filter = {
            query=controller.text,
            elements=access(win,"checkelementKinds"),
            types=access(win,"checkesotericatypes"), kinds=access(win,"checkEsotericaUnitKinds"),
        }
        if access(win, "iscollect") then filter.favorites = CS.CangJingGeMgr.Instance.collectlist end
        if number(access(win, "_type")) == 1 and ui.m_onlylrean.m_n0.selected then
            local npc = access(win, "_npc")
            if npc then
                filter.onlyLearn = function(id) return win:CheckEsoLearn(npc,id,"") end
            end
        end
        local rows = self:Filter(access(win,"allesoshowlist"),filter)
        -- Build completely before writing the renderer's list. The native
        -- click/learn/copy handlers still consume the same native identifiers.
        shown:Clear()
        for _, row in ipairs(rows) do shown:Add(row.id) end
        bookList.numItems = #rows
        return true
    end)
    return ok and result == true
end

local function menu()
    return GameMain:GetMod("ACSMobileScrollMenu")
end

local function buildPage(fast, shelf, category, query, offset)
    if not library:IsShelf(shelf) then return end
    local cabinet = CS.CangJingGeMgr.Instance
    local types = CS.XiaWorld.g_emEsotericaType
    local categories = {
        {label="全部秘籍"}, {label="收藏",favorite=true}, {label="法宝",type=types.Fabao},
        {label="术法",type=types.Skill}, {label="护体",type=types.Barrier},
        {label="炼丹",type=types.Dan}, {label="炼器",type=types.Refining},
        {label="功法",type=types.Gong}, {label="技艺",type=types.Art},
    }
    category = category or categories[1]
    local accepted = category.type and {Count=1, Contains=function(_, kind) return kind == category.type end}
    local rows = fast:Filter(cabinet.allesolist,{types=accepted,favorites=category.favorite and cabinet.collectlist or nil})
    for _, row in ipairs(rows) do
        -- The virtual list never asks for a search string when the input
        -- is empty. Generate each result's explanation only on demand.
        row.search = setmetatable({}, {__tostring=function()
            if not row.searchText then
                row.searchText = (row.label .. " " .. row.id .. " " .. description(row.definition,row.data)):lower()
            end
            return row.searchText
        end})
    end
    local function active() return library:IsShelf(shelf) end
    local function pickCategory(originalQuery)
        menu():Show(fast,{
            title="馆藏分类",rows=categories,active=active,
            back=function() buildPage(fast,shelf,category,originalQuery) end,
            choose=function(selected) buildPage(fast,shelf,selected,originalQuery) end,
        })
    end
    return menu():Show(fast,{
        title=title.." · "..category.label, rows=rows, query=query, offset=offset, active=active,
        wide=true, searchable=true, searchPrompt="搜索秘籍名称或效果",
        actions={
            {label="筛选类别",run=pickCategory},
            {label="原版藏经阁",run=function()
                if not active() then return end
                menu():Close(fast)
                CS.Wnd_CangJingGeWindow.Instance:Show(shelf,0,nil)
            end},
        },
        choose=function(row)
            if not active() or not cabinet.allesolist:Contains(row.id) then return end
            local body = description(row.definition,row.data)
            world:ShowMsgBox(body ~= "" and body or "暂无效果说明。",row.label)
        end,
    })
end

function fast:Open(shelf)
    local ok, ready, reason = pcall(buildPage,self,shelf)
    if not ok or not ready then
        if not ok then print("[快速查阅馆藏] " .. tostring(ready)) end
        world:ShowMsgBox(reason or "暂时无法读取馆藏，请在已完工的藏经阁书架重试。",title)
    end
end

local function selectShelf(_, shelf)
    if library:IsShelf(shelf) then
        GameMain.ACSAddAction(shelf,title,"res/Sprs/ui/icon_luru01","GameMain:GetMod('ACSFastLibrary'):Open(bind)",
            "按类别快速浏览、搜索和查看馆藏秘籍效果。")
    end
end

function fast:OnEnter()
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectBuilding,selectShelf,self)
end
function fast:OnLeave()
    GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectBuilding,self)
end
