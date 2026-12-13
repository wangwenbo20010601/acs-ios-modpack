local model = GameMain:GetMod("ACSShortcutGroups")

-- Keep presentation order independent of the order in which mods register.
-- Each rule provides a source group, then its actions in presentation order.
-- An unfamiliar action falls back to the first category that names its source.
local categories = {
    {id="general", name="通用", rules={
        {"修改器", "打开修改器"},
        {"自动化", "自动化管理"},
        {"葵花手册", "阅读手册"},
        {"触屏调速", "暂停", "1 倍速", "2 倍速", "3 倍速", "4 倍速", "5 倍速", "10 倍速", "15 倍速",
            "20 倍速", "25 倍速", "40 倍速", "60 倍速"},
    }},
    {id="map", name="地图房间", rules={
        {"地图工具", "房间温控", "批量房间温控", "房间面积上限", "同图新开", "春节小妖", "秘宝灵胎概率"},
    }},
    {id="fields", name="农事建造", rules={
        {"地图工具", "收获全部田地", "自动规划农田", "自动规划药田", "规划农田和药田围墙", "植物生长倍率"},
        {"更多的种植", "切换建造模式", "切换快速工作", "开局傀儡"},
    }},
    {id="inventory", name="物资仓储", rules={
        {"仓库", "整理仓库"},
        {"物品工具", "设置堆叠上限"},
        {"批量操作", "选中物品的批量操作"},
    }},
    {id="practice", name="弟子修炼", rules={
        {"地图工具", "参悟倍率"},
        {"天工录", "炼制与材料"},
        {"超级符师", "设置与绘符"},
        {"极乐世界", "打开面板", "一键换符", "一键放置", "开/关心境符管理"},
        {"修仙辅助——修炼辅助", "修炼辅助设置"},
        {"修仙辅助——自动治疗", "自动治疗设置"},
        {"法宝自动归阵", "法宝归阵设置"},
    }},
    {id="sect", name="历练门派", rules={
        {"地图工具", "历练管理（地图探索）"},
        {"代理事件", "查看城市事件", "智能代理人设置"},
        {"门派交易", "临时交易处"},
        {"掌门喜好", "了解各派掌门"},
    }},
    {id="tasks", name="清理作业", rules={
        {"地图工具", "自动搬运", "一键击杀小动物"},
        {"一键清理", "一键清除杂草", "一键清理垃圾", "一键清理粪便", "清理搞砸的饭菜",
            "一键清理树桩", "一键清理小石块", "清理地图灰尘污迹", "清理非本门人类尸体", "清理所有地面尸体"},
        {"批量操作", "批量食用", "批量狩猎选中动物", "批量屠宰选中动物尸体",
            "取消后续批量食用", "取消后续批量画符", "取消后续批量神通"},
        {"批量击杀", "处理已选目标"},
    }},
    {id="other", name="其他模组", rules={}},
}

local known, defaults = {}, {}
for _, group in ipairs(categories) do
    local order = 0
    for _, rule in ipairs(group.rules) do
        local source = rule[1]
        defaults[source] = defaults[source] or group.id
        local actions = known[source] or {}
        known[source] = actions
        for i=2,#rule do
            order = order+1
            actions[rule[i]] = {id=group.id, order=order}
        end
    end
end
-- New native batch actions normally belong beside the automation controls.
defaults["批量操作"] = "tasks"
defaults.Elysium = "practice"

local fullNames = {
    ["葵花手册"] = {["阅读手册"]="葵花手册"},
    ["天工录"] = {["炼制与材料"]="天工录 · 炼制与材料"},
    ["超级符师"] = {["设置与绘符"]="超级符师 · 设置与绘符"},
    ["极乐世界"] = {["打开面板"]="极乐世界 · 打开面板"},
    ["批量击杀"] = {["处理已选目标"]="批量击杀 · 处理已选目标"},
}

local function labelFor(source,name,rule)
    local names = fullNames[source]
    if names and names[name] then return names[name] end
    if not rule then return source.." · "..name end
    return name
end

function model:Build(adapter)
    local data = adapter and adapter.data
    if not data then return {} end
    local rows = {}
    for source, actions in data:getOrderedPairs() do
        for name, run in actions:getOrderedPairs() do
            if type(run) == "function" then
                local rule = known[source] and known[source][name]
                local id = rule and rule.id or defaults[source] or "other"
                local list = rows[id] or {}
                rows[id] = list
                list[#list+1] = {source=source, name=name, label=labelFor(source,name,rule), order=rule and rule.order or math.huge}
            end
        end
    end
    local result = {}
    for _,group in ipairs(categories) do
        local actions = rows[group.id]
        if actions then
            table.sort(actions, function(a,b)
                if a.order ~= b.order then return a.order < b.order end
                if a.source ~= b.source then return a.source < b.source end
                return a.name < b.name
            end)
            result[#result+1] = {id=group.id, name=group.name, actions=actions}
        end
    end
    return result
end
