local book = GameMain:GetMod("ACSMobileSunflowerHandbook")
local groups, retryAfter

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
    local function helpDictionary()
        if not dictionary then
            local flags = CS.System.Reflection.BindingFlags.__CastFrom(52)
            local field = manager:GetType():GetField("mapHelpData", flags)
            dictionary = field and field:GetValue(manager)
        end
        return dictionary
    end
    for _,page in ipairs(pages()) do
        local id, root, heading, body = page[1], page[2], page[3], page[4]
        local existing = manager:GetHelpDef(id)
        if not existing then
            if not helpDictionary() then return true end
            local entry = CS.XiaWorld.UIHelpDef()
            entry.Name, entry.Title, entry.Text = id, heading, body
            if root then entry.Root = root end
            dictionary:Add(id, entry)
        elseif (existing.Root or "") == (root or "") then
            local suffix = (existing.Title or ""):sub(#heading+1)
            if (existing.Title or ""):sub(1,#heading) == heading and suffix:match("^（1/%d+）$") then
                existing.Title, existing.Text = heading, body
            elseif not root and existing.Title == heading then
                local oldIntro = "展开「"..heading.."」，点子标题阅读。长文页码列在标题后。"
                if (existing.Text or ""):sub(1,#oldIntro) == oldIntro then existing.Text = body end
            end
        end
        -- A hot update may leave old continuation records in the native index.
        -- Limit removals to this exact article's former IDs, parent and titles.
        if root then
            local index = 2
            while true do
                local oldId = id.."_"..index
                local old = manager:GetHelpDef(oldId)
                if not old or old.Root ~= root then break end
                local prefix = heading.."（"..index.."/"
                local oldTitle = old.Title or ""
                if oldTitle:sub(1,#prefix) ~= prefix or not oldTitle:sub(#prefix+1):match("^%d+）$") then break end
                if not helpDictionary() then break end
                dictionary:Remove(oldId)
                index = index+1
            end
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

function book:Contents()
    if groups then return groups end
    local ordered, byId = {}, {}
    for _,entry in ipairs(pages()) do
        local id, root, label, body = entry[1], entry[2], entry[3], entry[4]
        if root then
            local topics = byId[root].topics
            topics[#topics+1] = {id=id, label=label, body=body}
        else
            local section = {id=id, label=label:gsub("^葵花手册 · ", ""), topics={}}
            ordered[#ordered+1], byId[id] = section, section
        end
    end
    groups = ordered
    return groups
end

function book:Open()
    refreshHelp()
    local connector = GameMain:GetMod("ACSMobileShortcutMenu", true)
    local returnToMenu = connector and connector:CaptureReturn()
    GameMain:GetMod("ACSNativeHandbook"):OpenFromConnector(returnToMenu)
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
end

function book:OnLeave()
    retryAfter = nil
end
