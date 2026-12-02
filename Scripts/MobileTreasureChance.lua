local event = GameMain:GetMod("ACSTreasureChance")
local scale, threshold, session = 10000, 5000, 0
local title = "秘宝灵胎概率"

function event:Roll(me)
    if threshold == 0 then return false end
    if threshold == scale then return true end
    return me:RandomInt(1, scale) <= threshold
end

function event:Configure()
    local menu = GameMain:GetMod("Windows", true)
    local picker = menu and menu:GetWindow("ModListWindow")
    if picker and picker.window and picker.window.isShowing then picker:Hide() end
    session = session + 1
    local active = session
    local caption = "前古至宝现世 · 输入 0 到 1 的概率（0.5 为 50%，最多四位小数）"
    CS.Wnd_Message.Show(caption, 2, function(value)
        if active ~= session or value == nil then return end
        session = session + 1
        local text = tostring(value):match("^%s*(.-)%s*$")
        if not text:match("^%d*%.?%d*$") or #(text:match("%.(%d*)$") or "") > 4 then
            world:ShowMsgBox(caption, title)
            return
        end
        local p = tonumber(text)
        if not p or p < 0 or p > 1 then world:ShowMsgBox(caption, title); return end
        threshold = math.floor(p * scale + 0.5)
        world:ShowMsgBox(string.format("本存档的灵胎概率已设为 %g%%。",threshold / 100),title)
    end, true, title, 1, 0, tostring(threshold / scale))
end

function event:OnEnter()
    local adapter = GameMain:GetMod("Jai_HotkeyAdapter",true)
    if adapter and adapter.register then
        adapter:register("地图工具",title,function() self:Configure() end)
    end
end

function event:OnSave() return {threshold=threshold} end
function event:OnLoad(data)
    session = session + 1
    local value = type(data) == "table" and tonumber(data.threshold)
    threshold = value and value >= 0 and value <= scale and value == math.floor(value) and value or 5000
end
function event:OnLeave() self:OnLoad(nil) end
function event:NeedSyncData() return true end
function event:OnSyncSave() return self:OnSave() end
function event:OnSyncLoad(data) self:OnLoad(data) end
