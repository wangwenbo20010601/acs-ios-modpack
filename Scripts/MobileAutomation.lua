-- Fetch a snapshot on demand. Do not add another per-frame world scan.
local panel=GameMain:GetMod("ACSMobileAutomation")
local key="ACSCommunityIOS.BackgroundProfile"
local names={"省电","均衡","流畅"}
local factors={2,1,0.5}
local profile=2
local session
local function service(id) return GameMain:GetMod(id,true) end
local function interval(seconds) return seconds*factors[profile] end
local function mapNow()
    local state=CS.XiaWorld.World.Instance
    return state and state.map
end

local function snapshot(map,show,active)
    local rows={}
    local function add(id,name,source,inspect)
        local worker=service(source)
        local ok,detail,enabled,toggle=pcall(inspect,worker)
        local row={id=id,label=name,actions={}}
        rows[#rows+1]=row
        if not worker or not ok or not detail then
            row.detail=worker and "暂时无法读取 · 请稍后刷新" or "模块未加载"
            return
        end
        row.detail=detail
        if type(enabled)=="boolean" then
            row.label=name.." · "..(enabled and "开" or "关")
            if toggle then
                row.actions[1]={label=enabled and "关闭" or "开启",run=function(q,y)
                    if not active() or service(source)~=worker then return end
                    local current,_,value=pcall(inspect,worker)
                    if current and value==enabled then toggle(worker,not enabled) end
                    show(q,y)
                end}
            end
        end
    end
    local function status(m) return m:AutomationStatus() end
    add("quench","自动淬体","ACSQuenchPlan",status)
    add("remote","小乾坤界","TouchRemoteCollection",status)
    add("pet","灵宠培养","ACSSpiritPetTraining",status)
    add("gear","找回原装备","ACSGearRecovery",function(m)
        return m:AutomationStatus(),m:IsEnabled(),m.Toggle
    end)
    add("gate","整田成熟才收获","ACSFieldHarvestGate",function(m)
        return "按农田、药田分别判断",m:IsEnabled(),m.Toggle
    end)
    for _,pair in ipairs({{"dying","弥留"},{"unconscious","昏迷"},{"corpse","尸体"}}) do
        local kind=pair[1]
        add(kind,"搬运"..pair[2],"ACSCorpseHaul",function(m)
            local r=m:GetSettings(map,kind)
            if not r.key then return "待设置 · 到自动搬运指定地点" end
            return "首选格 "..r.key.." · 已设 "..#r.sites.." 个落点",r.enabled,function(worker,on)
                local ok,why=worker:SetEnabled(map,on,kind)
                assert(ok,why)
            end
        end)
    end
    add("slaughter","自动屠宰","ACSCorpseHaul",function(m)
        return "关闭后停止自动巡查，保留手动狩猎",m:AutoSlaughter(),m.ToggleSlaughter
    end)
    add("execution","自动幽珀／劫灰","ACSInauspiciousExecution",function(m)
        local s=m:OnSave()
        local count=0
        for _ in pairs(s.orders) do count=count+1 end
        return s.worker and ((s.mode=="ash" and "劫灰" or "幽珀").." · 待处理 "..count) or "待指定执行弟子",s.enabled
    end)
    for _,pair in ipairs({{"search","自动搜身"},{"nurture","蕴养灵植"}}) do
        local option=pair[1]
        add(option,pair[2],"ACSCorpseCare",function(m)
            return m:LastCheckFailed() and "上次检查失败" or "按自动搬运中的规则执行",m:IsEnabled(option),
                function(worker) worker:Toggle(option) end
        end)
    end
    for _,pair in ipairs({{"ripe","灵植成熟提醒"},{"supplies","领取势力物资"},{"cards","淬体翻卡"}}) do
        local option=pair[1]
        add(option,pair[2],"ACSAutoUtilities",function(m)
            local note=option=="cards" and "只翻开卡片，选卡由淬体计划控制" or "游戏换日时检查"
            return m:HasFailed(option) and "本局出现过执行异常" or note,m:IsEnabled(option),
                function(worker) worker:Toggle(option) end
        end)
    end
    add("agent","智能代理人","ACSMobileCityEvents",function(m)
        return "事件到期优先采用有利选项",m:IsEnabled(),m.Toggle
    end)
    add("spring","春节小妖","ACSSpringImp",function(m)
        return "沿用原版出现频率",m:IsAutomatic(),m.SetAutomatic
    end)
    return rows
end

function panel:Open()
    local map,menu=mapNow(),service("ACSMobileScrollMenu")
    if not map or not menu then return end
    local connector,windows=service("ACSMobileShortcutMenu"),service("Windows")
    local back=connector and connector:CaptureReturn()
    local holder=windows and windows:GetWindow("ModListWindow")
    if holder and holder.window and holder.window.isShowing then holder:Hide() end
    local token={}
    session=token
    local function active() return session==token and mapNow()==map end
    local function close()
        if session~=token then return end
        session=nil
        menu:Close(panel)
        if back and mapNow()==map then back() end
    end
    local function show(q,y)
        if not active() then return end
        local controls={}
        for i,name in ipairs(names) do
            controls[i]={label=(i==profile and "✓ " or "")..name,run=function(query,offset)
                if not active() then return end
                profile=i
                local prefs=CS.UnityEngine.PlayerPrefs
                if prefs then prefs.SetInt(key,i);prefs.Save() end
                show(query,offset)
            end}
        end
        controls[4]={label="刷新状态",run=show}
        local rows=snapshot(map,show,active)
        for _,row in ipairs(rows) do row.search=row.label.." "..row.detail end
        local ok,why=menu:Show(panel,{title="自动化管理",wide=true,rowActions=true,rowActionSlots=1,
            actions=controls,rows=rows,query=q,offset=y,searchable=true,pause=false,
            notice="后台检查间隔 ×"..factors[profile].." · 仅调整巡查频率，搬运优先级和收纳间隔不变",
            active=active,back=close,close=close})
        if not ok then
            close()
            if world and world.ShowMsgBox then world:ShowMsgBox(tostring(why or "无法打开面板"),"自动化管理") end
        end
    end
    show()
end
local function register()
    local adapter=service("Jai_HotkeyAdapter")
    if adapter and adapter.register then adapter:register("自动化","自动化管理",function() panel:Open() end) end
end
function panel:OnInit() register() end
function panel:OnEnter()
    local prefs=CS.UnityEngine.PlayerPrefs
    local value=prefs and prefs.GetInt(key,2) or 2
    profile=factors[value] and value or 2
    GameMain.ACSBackgroundInterval=interval
    register()
end
function panel:OnLeave()
    session=nil
    if GameMain.ACSBackgroundInterval==interval then GameMain.ACSBackgroundInterval=nil end
    local menu=service("ACSMobileScrollMenu")
    if menu then menu:Close(self) end
end
