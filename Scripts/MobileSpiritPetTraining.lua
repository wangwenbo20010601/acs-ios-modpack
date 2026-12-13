local training = GameMain:GetMod("ACSSpiritPetTraining")
local title = "灵宠培养"
local options, entered, elapsed = {}, false, 0
local directions = {off="关闭", spirit="偏灵", fierce="偏煞"}
local exerciseNames = {
    native="原版锻炼倾向", recommend="按方向推荐", TrainHuTi="护体", TrainNeiDan="御丹",
    TrainQiGan="灵气", TrainLingZhi="灵智", TrainShuFa="术法",
}
local exerciseOrder = {"recommend", "native", "TrainHuTi", "TrainNeiDan", "TrainQiGan", "TrainLingZhi", "TrainShuFa"}
local recommended = {spirit="TrainHuTi", fierce="TrainNeiDan"}
local protectedBehavior = {
    BiteBuilding=true, BiteClothes=true, BiteOuter=true, BiteInner=true, BiteVisitor=true, BiteIncoming=true,
    BiteExpel=true, AtkDizzyOuter=true, AtkDizzyInner=true, AtkDizzyComing=true, AtkDizzyVisitor=true,
    FeedTongXie=true, ShitAtDogHouse=true, ShitAtStorage=true, ShitOnBed=true, ShitInFarm=true,
    ShitAtPlants=true,
}
local function number(value)
    local kind = type(value)
    local result = kind == "userdata" and Lib.ToNumber(value) or tonumber(value)
    if result and result == result and math.abs(result) < math.huge then return result end
end

local function home()
    local game = CS.XiaWorld
    local state = game.World.Instance
    local mode = game.g_emGameMode
    if state and not GameMain:IsLoading() and (state.GameMode == mode.Normal or state.GameMode == mode.HardCore) then
        return state.map
    end
end

local function actualPet(npc, map)
    return npc and map and npc.map == map and npc.IsValid and npc.IsLingShou and not npc.IsDeath
        and type(npc.RaceDefName) == "string" and npc.RaceDefName ~= ""
end

local function manager()
    return CS.XiaWorld.LingShouMgr and CS.XiaWorld.LingShouMgr.Instance
end

local function level(def, weight)
    local levels = def.LevelUp
    local count = levels and math.min(number(levels.Count) or 0, 5) or 0
    if count < 1 then return end
    for i=0,count-1 do
        local row = levels[i]
        local threshold = row and number(row.Exp)
        if not threshold then return end
        if weight < threshold then return i+1 end
    end
    return count
end

local function spiritFeedback(native, def, action, weight, low, high, step, goal, encourage)
    local justice = native:GetLsActionJustice(action)
    if not justice then return end
    local function score(exp)
        local index = level(def, exp)
        return index and number(justice:GetJustice(index))
    end
    local present = score(weight)
    if not present then return end

    local best, bestImmediate, bestFuture = nil, 0, 0
    for _, delta in ipairs({step, -step}) do
        local nextWeight = math.max(low, math.min(high, weight+delta))
        if nextWeight ~= weight and (delta < 0 or encourage) then
            local nextScore = score(nextWeight)
            local finalScore = score(delta > 0 and high or low)
            if nextScore and finalScore then
                local immediate, future = goal*(nextScore-present), goal*(finalScore-present)
                if immediate > bestImmediate or (immediate == bestImmediate and future > bestFuture) then
                    best, bestImmediate, bestFuture = delta, immediate, future
                end
            end
        end
    end
    return best
end

local function feedback(native, npc, setting, action)
    if action:sub(1,3) == "Eat" then return end
    local def = native:GetActionDef(action)
    if not def or def.Type == "Eat" then return end
    local low, high, step = number(def.MinExp), number(def.MaxExp), number(def.CExp)
    if not low or not high or not step or low >= high or step <= 0 then return end
    local weight = number(native:GetActionExp(npc, action))
    if not weight then return end

    if def.Type == "Train" then
        local exercise = setting.exercise == "recommend" and recommended[setting.direction] or setting.exercise
        if exercise == "native" or not exerciseNames[action] then return end
        if action == exercise and weight < high then return step end
        if action ~= exercise and weight > low then
            local focus = number(native:GetLsProperty(exercise:sub(6), npc))
            if focus and focus < 100 then return -step end
        end
        return
    end
    local spirit = setting.direction == "spirit"
    return spiritFeedback(native, def, action, weight, low, high, step, spirit and 1 or -1,
        spirit or not protectedBehavior[action])
end

local function scan(native, npc, setting)
    local data = native:GetLsData(npc)
    local history = data and data.happens
    local count = history and number(history.Count) or 0
    for i=0,count-1 do
        local event = history[i]
        local action, happened = event and event.action, event and number(event.happen)
        if type(action) == "string" and happened and happened >= setting.since
            and (not setting.seen[action] or happened > setting.seen[action]) then
            local delta = feedback(native, npc, setting, action)
            -- Native training keeps the entry visible. It can be chosen by hand again.
            -- Automatic feedback applies once to the timestamp for each behavior.
            setting.seen[action] = happened
            if delta then native:AddActionWeight(npc, action, delta) end
        end
    end
end

local function tick()
    local map = home()
    local native = map and manager()
    local npc = native and native.runningLs
    if not actualPet(npc, map) then return end
    local setting = options[npc.RaceDefName]
    if setting and setting.direction ~= "off" then scan(native, npc, setting) end
end

local function change(npc, field, value)
    local race = npc.RaceDefName
    local config = options[race]
    if not config then
        config = {direction="off", exercise="recommend", since=0, seen={}}
        options[race] = config
    end
    if config[field] ~= value then
        config[field] = value
        config.since = number(CS.XiaWorld.World.Instance.TolSecondD) or 0
    end
end

function training:Open(npc)
    local map = home()
    local native = map and manager()
    if not entered or not actualPet(npc, map) or not native or native.runningLs ~= npc then return end
    local scroll = GameMain:GetMod("ACSMobileScrollMenu", true)
    if not scroll then return end

    local setting = options[npc.RaceDefName]
    local direction = setting and setting.direction or "off"
    local exercise = setting and setting.exercise or "recommend"
    local rows = {}
    local function row(field, key, label, detail, selected)
        rows[#rows+1] = {field=field, key=key, label=label..(selected and " ✓" or ""), detail=detail}
    end
    row("direction", "off", "关闭自动培养", "由你手动处理灵宠的行为反馈。", direction == "off")
    row("direction", "spirit", "自动培养 · 偏灵", "偏向助人、防御。", direction == "spirit")
    row("direction", "fierce", "自动培养 · 偏煞", "偏向对敌、屠宰和进攻。", direction == "fierce")
    for _, key in ipairs(exerciseOrder) do
        local detail = key == "recommend" and "偏灵优先护体，偏煞优先御丹。" or nil
        local label = key == "native" and exerciseNames[key] or "锻炼 · "..exerciseNames[key]
        row("exercise", key, label, detail, exercise == key)
    end
    local function active()
        return entered and home() == map and actualPet(npc,map) and native.runningLs == npc
    end
    local ok, reason = scroll:Show(self, {title=title, rows=rows, active=active, choose=function(selected)
        if not active() then return end
        change(npc, selected.field, selected.key)
        self:Open(npc)
    end})
    if not ok then world:ShowMsgBox(reason or "无法打开灵宠培养设置。", title) end
end

local function decorate(_, npc)
    if not actualPet(npc, home()) then return end
    local native = manager()
    if not native or native.runningLs ~= npc then return end
    local command = "GameMain:GetMod('ACSSpiritPetTraining'):Open(bind)"
    local hint = "设置灵煞方向和锻炼倾向，饮食反馈由你决定。"
    if GameMain.ACSAddAction then
        GameMain.ACSAddAction(npc, title, nil, command, hint)
    else
        npc:RemoveBtnData(title)
        npc:AddBtnData(title, nil, command, hint, nil)
    end
end

function training:OnEnter()
    if entered then return end
    entered, elapsed = true, 0
    GameMain:GetMod("_Event"):RegisterEvent(g_emEvent.SelectNpc, decorate, self)
end

function training:OnStep(dt)
    if not entered or not next(options) then return end
    elapsed = elapsed+(number(dt) or 0)
    if elapsed < (GameMain.ACSBackgroundInterval and GameMain.ACSBackgroundInterval(1) or 1) then return end
    elapsed = 0
    local ok, reason = pcall(tick)
    if ok then self.error=nil end
    if not ok and self.error ~= tostring(reason) then
        self.error = tostring(reason)
        print("[ACSSpiritPetTraining] "..self.error)
    end
end

function training:AutomationStatus()
    local spirit,fierce=0,0
    for _,s in pairs(options) do
        if s.direction=="spirit" then spirit=spirit+1 elseif s.direction=="fierce" then fierce=fierce+1 end
    end
    if self.error then return "最近检查失败，请查看灵宠培养设置" end
    if spirit+fierce==0 then return "未设置 · 点灵宠选择培养方向" end
    return "偏灵 "..spirit.." 类 · 偏煞 "..fierce.." 类"
end

function training:OnSave()
    local data = {}
    for race, setting in pairs(options) do
        local seen = {}
        for action, happened in pairs(setting.seen) do seen[action] = happened end
        data[race] = {direction=setting.direction, exercise=setting.exercise, since=setting.since, seen=seen}
    end
    return data
end

function training:OnLoad(data)
    options, elapsed, self.error = {}, 0, nil
    if type(data) ~= "table" then return end
    for race, row in pairs(data) do
        if type(race) == "string" and type(row) == "table" and directions[row.direction] then
            local seen = {}
            for action, stamp in pairs(type(row.seen) == "table" and row.seen or {}) do
                local happened = number(stamp)
                if type(action) == "string" and happened and happened >= 0 then seen[action] = happened end
            end
            options[race] = {
                direction=row.direction, exercise=exerciseNames[row.exercise] and row.exercise or "recommend",
                since=number(row.since) or 0, seen=seen,
            }
        end
    end
end

function training:OnLeave()
    if entered then GameMain:GetMod("_Event"):UnRegisterEvent(g_emEvent.SelectNpc, self) end
    local scroll = GameMain:GetMod("ACSMobileScrollMenu", true)
    if scroll then scroll:Close(self) end
    entered = false
    self:OnLoad(nil)
end

function training:NeedSyncData() return true end
function training:OnSyncSave() return self:OnSave() end
function training:OnSyncLoad(data) self:OnLoad(data) end
