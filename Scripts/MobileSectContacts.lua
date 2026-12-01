local contacts = GameMain:GetMod("MobileSectContacts")
local title = "了解各派掌门"
local preferenceSlots = {"LikeItem", "LikeItem2", "LikeItem3", "LikeItem4"}

local function readLeader(id, schools, trade, journal, types)
    -- SettingSchoolIds also contains factions without a trading sect.
    if not trade:IsSchoolValid(id) or not trade:GetSchoolTradeDef(id) then return end
    local data = trade.SchoolTrade:Get(id, true)
    if not data then return end
    -- The world map initializes (or replaces a deceased) leader on first opening
    -- a sect. Get() alone returns a trade record with a nil Leader on a new save.
    data:FindLeader()
    local leader = data.Leader
    if not leader then return end
    local seed = Lib.ToNumber(leader.lseed)
    if seed <= 0 then return end
    journal:KnowNpcAllData(seed, false)
    assert(journal:GetKnowNpcData(seed), "掌门资料未登记")
    local name = schools:GetSchoolName(id, false).." · "..leader.name
    local gifts = {}
    for i, key in ipairs(preferenceSlots) do
        if journal:IsKnowNpc(seed, types[key]) then
            local value = journal:GetNpcKnowDataDesc(seed, types.LikeItem, i-1)
            if value and value ~= "" then gifts[#gifts+1] = value end
        end
    end
    return {name=name, gifts=#gifts>0 and table.concat(gifts,"、") or "暂无已记录的心仪物品"}
end

local function revealLeaders()
    local windows = GameMain:GetMod("Windows", true)
    local picker = windows and windows:GetWindow("ModListWindow")
    if picker and picker.window and picker.window.isShowing then picker:Hide() end
    local game = CS.XiaWorld
    local schools = game.SchoolGlobleMgr
    local ids = schools.SettingSchoolIds
    local trade, journal = game.TradeMgr.Instance, game.JianghuMgr.Instance
    if not (ids and schools.Instance and trade and trade.SchoolTrade and journal) then
        world:ShowMsgBox("请载入门派存档后再查看掌门资料。", title)
        return
    end
    local rows, seen, failed, firstError = {}, {}, 0, nil
    for i=0,Lib.ToNumber(ids.Count)-1 do
        local id = Lib.ToNumber(ids[i])
        if not seen[id] then
            seen[id] = true
            local ok, row = pcall(readLeader,id,schools.Instance,trade,journal,game.g_emJHNpcDataType)
            if not ok then
                failed = failed+1
                firstError = firstError or tostring(row)
            elseif row then rows[#rows+1] = row end
        end
    end
    if #rows==0 then
        local reason = firstError and ("未能读取掌门资料。\n"..firstError)
            or "当前存档没有可查询的门派掌门。"
        world:ShowMsgBox(reason, title)
        return
    end
    local heading = string.format("已登记 %d 位掌门", #rows)
    if failed>0 then heading=heading..string.format("，%d 派未能读取",failed) end
    local names = {}
    for i,row in ipairs(rows) do names[i]=row.name end
    local shown = pcall(function()
        world:ShowSelectBox(heading.." · 选择一位查看喜好",names,1,1,function(indices)
            if not indices or Lib.ToNumber(indices.Count)==0 then return end
            local row=rows[Lib.ToNumber(indices[0])+1]
            if row then world:ShowMsgBox(row.name.."\n心仪之物　"..row.gifts,title) end
        end)
    end)
    if not shown then
        local lines = {heading}
        for _,row in ipairs(rows) do lines[#lines+1]=row.name.."　"..row.gifts end
        world:ShowMsgBox(table.concat(lines,"\n"), title)
    end
end

local function click()
    local ok, err = pcall(revealLeaders)
    if not ok then world:ShowMsgBox("未能读取掌门资料。\n"..tostring(err),title) end
end

local function enteredChat(_, thing, event)
    if not event or event[1] ~= 1 or event[0] ~= CS.Wnd_JianghuTalk.Instance then return end
    local found, seed = pcall(function() return event[0].targetseed end)
    if not found or seed == nil then return end
    local journal = CS.XiaWorld.JianghuMgr.Instance
    if journal then
        journal:KnowNpcAllData(seed)
        journal:AddKnowNpcData(seed, CS.XiaWorld.g_emJHNpcDataType.None, 100)
    end
end

local function registerMenu(self)
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and type(menu.register)=="function" and self.menu~=menu then
        menu:register("掌门喜好", title, click)
        self.menu = menu
    end
end

function contacts:OnEnter() registerMenu(self) end
function contacts:OnAfterLoad() registerMenu(self) end
function contacts:OnInit()
    registerMenu(self)
    if xlua and xlua.private_accessible then
        local hasChat = pcall(function() xlua.private_accessible(CS.Wnd_JianghuTalk) end)
        if hasChat then
            GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.WindowEvent, enteredChat, self)
        end
    end
end
