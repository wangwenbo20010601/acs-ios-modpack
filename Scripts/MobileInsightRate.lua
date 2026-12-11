local insight = GameMain:GetMod("ACSInsightRate")
local title = "参悟倍率"
local hotkey = "ACSInsightRate"
local default = 1.5
local rate, adapter, entered = default, nil, false
local previous, oldMap, elapsed = {}, nil, 0
local generation = 0

local function number(value)
    local kind = type(value)
    local n = kind == "userdata" and Lib.ToNumber(value) or tonumber(value)
    if n and n == n and math.abs(n) < math.huge then return n end
end

local function home()
    if not entered or GameMain:IsLoading() then return end
    local engine = CS.XiaWorld
    local current = engine.World.Instance
    if not current then return end
    local modes = engine.g_emGameMode
    if current.GameMode == modes.Normal or current.GameMode == modes.HardCore then return current.map end
end

local function step(map)
    if not map or oldMap ~= map then previous, oldMap = {}, map end
    if not map then return end
    local engine = CS.XiaWorld
    local population = map.Things:GetPlayerActiveNpcs(engine.g_emNpcRaceType.Wisdom)
    local latest = {}
    for i = 0, number(population.Count) - 1 do
        local npc = population[i]
        if npc.IsValid and npc.IsPlayerThing and npc.IsDisciple and not npc.IsVistor
            and npc.GongKind == engine.g_emGongKind.Dao then
            local person = npc.PropertyMgr.Practice
            local total = person and number(person.TreeExp_TotalAdd)
            if total then
                local before = previous[person]
                if before and total > before and rate ~= 1 then
                    -- Native AddTreeExp increases TreeExp_TotalAdd for awards only.
                    -- Immediate mode applies the exact correction without smartness
                    -- or mood being multiplied a second time.
                    person:AddTreeExp((total - before) * (rate - 1), true)
                    total = number(person.TreeExp_TotalAdd)
                end
                latest[person] = total
            end
        end
    end
    previous = latest
end

local function sample(map)
    local ok, err = pcall(step, map)
    if not ok then
        previous = {}
        if insight.lastError ~= tostring(err) then
            insight.lastError = tostring(err)
            print("[参悟倍率] " .. insight.lastError)
        end
    end
    return ok
end

function insight:Settings()
    local map = home()
    if not map then return end
    local token = generation
    CS.Wnd_Message.Show(tostring(rate),2,function(text)
        if text == nil or generation ~= token or home() ~= map then return end
        local value = number(text)
        if not value or value < 0.1 or value > 10 then
            world:ShowMsgBox("请输入 0.1 至 10 的倍率，1 为游戏原速。",title)
            return
        end
        if not sample(map) then
            world:ShowMsgBox("当前版本未能读取原生参悟累计值。",title)
            return
        end
        rate = value
        world:ShowMsgBox(("本档参悟获取倍率为 %g 倍。"):format(rate),title)
    end,true,"参悟倍率（默认 1.5，范围 0.1 至 10）",1,0,"")
end

local function register()
    local current = GameMain:GetMod("Jai_HotkeyAdapter",true)
    if current and current ~= adapter and type(current.register) == "function" then
        current:register("地图工具",title,function() insight:Settings() end)
        adapter = current
    end
end

function insight:OnInit() register() end
function insight:OnEnter()
    entered, elapsed = true, 0
    register()
    sample(home())
end
function insight:OnStep(dt)
    if not entered then return end
    elapsed = elapsed + (number(dt) or 0)
    if elapsed < 0.5 then return end
    elapsed = 0
    if not adapter then register() end
    sample(home())
end
function insight:OnSetHotKey()
    return {{ID=hotkey,Name=title,Type="Mod",InitialKey1="",InitialKey2="",IgnoreCombinationkeys=""}}
end
function insight:OnHotKey(id,state)
    if id == hotkey and state == "down" then self:Settings() end
end
function insight:OnSave()
    return {rate=rate}
end
function insight:OnLoad(data)
    local value = type(data) == "table" and number(data.rate)
    rate = value and value >= 0.1 and value <= 10 and value or default
    previous, oldMap, elapsed = {}, nil, 0
    generation = generation + 1
end
function insight:OnSyncSave() return self:OnSave() end
function insight:OnSyncLoad(data) self:OnLoad(data) end
function insight:OnBeforeSave() sample(home()) end
function insight:OnAfterLoad() sample(home()) end
function insight:OnLeave()
    entered, previous, oldMap = false, {}, nil
    generation = generation + 1
end
