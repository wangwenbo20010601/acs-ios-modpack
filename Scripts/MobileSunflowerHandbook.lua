local book = GameMain:GetMod("ACSMobileSunflowerHandbook")
local pending, groups, retryAfter

local function pages()
    return GameMain:GetMod("ACSSunflowerPages").entries
end

-- Wnd_Help builds its menu from UILogicMgr's HelpDef dictionary. Some
-- mobile installs load the stock entries but omit a mod's separate help XML.
local function registerNativePages()
    local logic = CS.XiaWorld.UILogicMgr
    if not logic then return true end
    local manager = logic.Instance
    local roots = manager and manager:GetHelpChildren(nil)
    if not roots or roots.Count == 0 then return false end
    local dictionary
    for _,page in ipairs(pages()) do
        if not manager:GetHelpDef(page[1]) then
            if not dictionary then
                local field = manager:GetType():GetField("mapHelpData", CS.System.Reflection.BindingFlags.__CastFrom(52))
                if not field then return true end
                dictionary = field:GetValue(manager)
            end
            local entry = CS.XiaWorld.UIHelpDef()
            entry.Name, entry.Title, entry.Text = page[1], page[3], page[4]
            if page[2] then entry.Root = page[2] end
            dictionary:Add(entry.Name, entry)
        end
    end
    return true
end

local function refreshHelp()
    -- The direct reader also works on builds without native help bindings.
    local ok, ready = pcall(registerNativePages)
    retryAfter = nil
    if ok and not ready then
        retryAfter = CS.UnityEngine.Time.realtimeSinceStartup + 2
    elseif not ok and book.lastError ~= tostring(ready) then
        book.lastError = tostring(ready)
        print("[葵花手册] "..book.lastError)
    end
end

local function contents()
    if groups then return groups end
    local ordered, byId, chapters = {}, {}, {}
    for _,page in ipairs(pages()) do
        if not page[2] then
            local section = {label=page[3]:gsub("^葵花手册 · ", ""), topics={}}
            ordered[#ordered+1], byId[page[1]] = section, section
        else
            local id = page[1]:gsub("_%d+$", "")
            local topic = chapters[id]
            if not topic then
                topic = {id=id, label=page[3]:gsub("（%d+/%d+）$", ""), pages={}}
                chapters[id] = topic
                table.insert(byId[page[2]].topics, topic)
            end
            table.insert(topic.pages, page)
        end
    end
    groups = ordered
    return groups
end

function book:Contents()
    return contents()
end

local function read(ui, topic, index, back)
    local page = topic.pages[index]
    local labels, actions = {}, {}
    local function add(label, action)
        labels[#labels+1], actions[#actions+1] = label, action
    end
    if index > 1 then add("上一页", function() read(ui, topic, index-1, back) end) end
    if index < #topic.pages then add("下一页", function() read(ui, topic, index+1, back) end) end
    add("返回目录", back)
    local chosen = false
    world:ShowStoryBox(page[4], page[3], labels, function(i)
        if not chosen and ui.active() then
            local action = actions[i+1] -- Wnd_StorySelect supplies a zero-based index.
            if action then
                chosen = true
                -- ClickIndex closes this story *after* the callback returns.
                pending = function() if ui.active() then action() end end
            end
        end
    end)
    -- Story screens normally open scrolled to the latest line of dialogue.
    pcall(function()
        local win = CS.Wnd_StorySelect.Newest
        local desc = win.contentPane:GetChild("desc").asCom
        if desc.scrollPane then desc.scrollPane:SetPosY(0, false) end
    end)
end

function book:Open()
    pending = nil
    refreshHelp()
    local connector = GameMain:GetMod("ACSMobileShortcutMenu", true)
    local returnToMenu = connector and connector:CaptureReturn()
    local editor = GameMain:GetMod("ACSModifierTouch")
    local ui = editor:Session(nil)
    local function home()
        local rows = {}
        for _,section in ipairs(contents()) do
            local function show(query, number)
                ui.browse(section.label, section.topics, function(topic,q,p)
                    read(ui, topic, 1, function() show(q,p) end)
                end, home, query, number)
            end
            rows[#rows+1] = {section.label, function() show() end}
        end
        rows[#rows+1] = {"返回上级", function()
            editor:CloseSession()
            if returnToMenu then returnToMenu() end
        end}
        ui.pick("葵花手册", rows)
    end
    home()
end

function book:OnInit()
    local adapter = GameMain:GetMod("Jai_HotkeyAdapter", true)
    if adapter and adapter.register then
        adapter:register("葵花手册", "阅读手册", function() self:Open() end)
    end
end

function book:OnEnter()
    self:OnInit()
    refreshHelp()
end

function book:OnRender()
    if retryAfter and CS.UnityEngine.Time.realtimeSinceStartup >= retryAfter then refreshHelp() end
    if pending then
        local action = pending
        pending = nil
        action()
    end
end

function book:OnLeave()
    pending, retryAfter = nil, nil
end
