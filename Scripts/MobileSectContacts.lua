local contacts = GameMain:GetMod("MobileSectContacts")

local function revealLeaders()
    local world = CS.XiaWorld
    local guilds = world.SchoolGlobleMgr.m_mapSchoools
    local trade = world.TradeMgr.Instance
    local notes = world.JianghuMgr.Instance
    if not guilds or not trade or not trade.SchoolTrade or not notes then return end
    for school in pairs(guilds) do
        local partner = trade.SchoolTrade:Get(school)
        if partner and partner.Leader then
            notes:KnowNpcAllData(partner.Leader.lseed)
        end
    end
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

function contacts:OnInit()
    local menu = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if menu and menu.register then
        menu:register("掌门喜好", "了解各派掌门", revealLeaders)
    end
    if xlua and xlua.private_accessible then
        local hasChat = pcall(function() xlua.private_accessible(CS.Wnd_JianghuTalk) end)
        if hasChat then
            GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.WindowEvent, enteredChat, self)
        end
    end
end
