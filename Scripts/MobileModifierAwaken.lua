local mod=GameMain:GetMod("ACSModifierAwaken")
local species={Item_ChickenEgg="Chicken",Item_SnakeEgg="Snake",Item_TurtleEgg="Turtle",Item_LongEgg="MiniLong",Item_FengEgg="MiniFeng"}
local function n(v) return type(v)=="number" and v or Lib.ToNumber(v) end
local function eggStep(t)
    local steps=t.m_listStep
    if steps then
        for i=0,n(steps.Count)-1 do
            local step=steps[i]
            if step:GetType().FullName=="XiaWorld.ThingStep.EggBirthStep" then return step end
        end
    end
end
local function current(t)
    local map=CS.XiaWorld.World.Instance.map
    return map and t.IsValid and t.map==map and t.AtG and CS.XiaWorld.ThingMgr.Instance:FindThingByID(n(t.ID))==t
end
function mod:Choices(t,kind)
    if not current(t) then return {} end
    local rows={}
    if kind=="Item" and species[t.def.Name] then
        local step=eggStep(t)
        rows[#rows+1]={step and "催孵已受精的蛋" or "为这枚蛋受精",step and "hatch" or "fertilize"}
    end
    if kind=="Building" or kind=="Plant" or kind=="Item" then
        local mgr=CS.XiaWorld.TongLingMgr.Instance
        if mgr and mgr:GetTongLingData(n(t.ID)) then rows[#rows+1]={"造化塑体","transform"}
        else rows[#rows+1]={"使物件通灵","awaken"} end
    end
    return rows
end
function mod:Apply(t,kind,action)
    assert(current(t),"原物件已离开地图")
    if kind=="Item" then
        assert(n(t.Count)==1,"请先拆出单个物品")
        assert(n(t.InWhoseHand)<=0 and n(t.InWhoseBag)<=0 and n(t.EquipByWho)<=0,"物品已由人物持有")
    end
    assert(not (t.Lock and t.Lock.IsLocked),"物件正被其他任务使用")
    local e=CS.XiaWorld
    if action=="fertilize" or action=="hatch" then
        local race=assert(species[t.def.Name],"没有找到这种蛋的孵化种族")
        local step=eggStep(t)
        if action=="hatch" then
            assert(step and step.RaceDefName==race,"蛋的受精状态已经变化")
            step.RunPregnentTime=n(step.PregnentTime)
            return "孵化进度已满，达到该蛋的孵化环境后由游戏生成幼兽。"
        end
        assert(not step,"这枚蛋已经受精")
        local def=e.NpcMgr.Instance:GetRaceDef(race)
        assert(def and def.racePregnant and def.racePregnant.PregnantItem==t.def.Name,"蛋与种族定义不匹配")
        local fresh=e.ThingStep.EggBirthStep()
        fresh.RaceDefName=race
        fresh.PregnentTime=n(def.racePregnant.PregnantTime)
        assert(fresh.PregnentTime>0,"没有有效的孵化时间")
        t:SetNoStackFlag(0)
        local ok,installed=pcall(t.AddStep,t,fresh)
        if not ok or not installed then
            if not eggStep(t) then t:ClearNoStackFlag(0) end
            error("游戏没有完成孵化登记，请重新查看这枚蛋。")
        end
        return "这枚蛋已受精。"
    end
    local mgr=e.TongLingMgr.Instance
    local id=n(t.ID)
    if action=="awaken" then
        assert(not mgr:GetTongLingData(id),"物件已经通灵")
        local spirit=mgr:SetItemTongLing(id,1,e.TongLingMgr.TongLingType.Active,1,0)
        assert(spirit and mgr:GetTongLingData(id),"游戏没有接受该物件通灵")
        return "物件已通灵。"
    end
    assert(action=="transform" and mgr:GetTongLingData(id),"请先使物件通灵")
    mgr:ZaoHuaSuTi(id)
    return "已向游戏发起塑体，请按原生提示继续。"
end
