-- The game's SimpleWindow supplies the touchable rich-text links and close button.
local editor = GameMain:GetMod("ACSQuenchEditor")
local window,session
local render
local function service(name) return GameMain:GetMod(name,true) end
local function escape(s)
    return tostring(s or ""):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
end
local function message(s) world:ShowMsgBox(s,"淬体计划") end
local function labelText(id)
    local info=service("ACSQuenchCatalog"):Get(id)
    return info and info.name or id
end
local function displayPart(part) return part.name or part.id end

local function refreshLevels(s)
    local engine=service("ACSQuenchGame")
    local ok,levels=pcall(engine.Levels,engine,s.npc,s.part.id)
    s.levels=ok and type(levels)=="table" and levels or nil
end

local function partsPage(s)
    s.mode="parts"
    s.page=s.partPage or 1
    s.draft=nil
end
local function editPart(s,part)
    local plan=service("ACSQuenchPlan"):GetPlan(s.npc.ID,part.id)
    s.part=part
    s.draft=plan and plan.targets or {}
    s.rerolls=service("ACSQuenchPlan"):Rerolls()
    s.catalog=service("ACSQuenchCatalog"):List(part.partName or part.id,part.kind,part.baseCache)
    s.mode,s.page="edit",1
    refreshLevels(s)
end

local function setMode(s,mode,page)
    s.mode,s.page=mode,page or 1
end

local function realSize(w)
    local root=CS.FairyGUI.GRoot.inst
    local width=math.max(260, math.min(710,root.width-20))
    local height=math.max(230, math.min(530,root.height-24))
    w:SetSize(width,height)
    local pane=w.window.contentPane
    pane:SetSize(width,height,true)
    if pane.m_frame then pane.m_frame:SetSize(width,height) end
    if pane.m_html then
        pane.m_html:SetSize(width-40,height-62)
        pane.m_html:SetXY(18,50)
    end
    w.window:SetXY(math.max(0,(root.width-width)/2),math.max(0,(root.height-height)/2))
    return height
end

render=function()
    local s=session
    if not s or not window then return end
    local lines,actions={},{}
    local function line(text) lines[#lines+1]=text end
    local function link(title,fn)
        actions[#actions+1]=fn
        local key=string.format("%d_%d",s.revision,#actions)
        return "<a href='"..key.."'><font color='#176071'>"..escape(title).."</font></a>"
    end
    local function back(mode,page) setMode(s,mode,page) end
    local function paginate(total,each,draw)
        local pages=math.max(1,math.ceil(total/each))
        s.page=math.max(1,math.min(s.page,pages))
        for i=(s.page-1)*each+1,math.min(s.page*each,total) do draw(i) end
        if pages>1 then
            local controls={}
            if s.page>1 then
                controls[#controls+1]=link("上一页",function() s.page=s.page-1 end)
            end
            controls[#controls+1]=s.page.." / "..pages
            if s.page<pages then
                controls[#controls+1]=link("下一页",function() s.page=s.page+1 end)
            end
            if pages-s.page>=5 then controls[#controls+1]=link("后五页",function() s.page=s.page+5 end) end
            if s.page>=6 then controls[#controls+1]=link("前五页",function() s.page=s.page-5 end) end
            line(table.concat(controls,"　"))
        end
    end
    s.revision=s.revision+1
    local planMod=service("ACSQuenchPlan")
    local perPage=math.max(2,math.min(8,math.floor((s.height-185)/35)))
    if s.mode=="parts" then
        window:SetTitle("淬体计划 · "..tostring(s.npc.Name or s.npc.ID))
        line("选择身体部位")
        paginate(#s.parts,perPage,function(i)
            local part=s.parts[i]
            local saved=planMod:GetPlan(s.npc.ID,part.id)
            local state=""
            if saved then state=saved.enabled and "　已启用" or (saved.status=="done" and "　已达标" or "　已停用") end
            line(link(displayPart(part)..state,function() s.partPage=s.page; editPart(s,part) end))
        end)
    elseif s.mode=="edit" then
        window:SetTitle("淬体计划 · "..displayPart(s.part))
        line(link("返回部位",function() partsPage(s) end).."　"..
            link("添加词条",function() back("labels",s.labelPage) end).."　"..
            link("共用重抽上限 "..s.rerolls.." 次",function() back("rerolls") end))
        local saved=planMod:GetPlan(s.npc.ID,s.part.id)
        if saved and saved.message then line(escape(saved.message)) end
        if #s.draft==0 then line("尚未设定目标。点击「添加词条」。")
        else line("优先级　词条　当前 / 目标层数（点词条调整）") end
        paginate(#s.draft,math.max(2,perPage-2),function(i)
            local t=s.draft[i]
            local current=s.levels and tostring(s.levels[t.id] or 0) or "?"
            line(link(i.."　"..labelText(t.id).."　"..current.." / "..t.level,function()
                s.target=i
                s.digits=tostring(t.level)
                s.replaceDigits=true
                s.editPage=s.page
                back("level")
            end))
        end)
        local choices={link(#s.draft>0 and "保存并启用" or "保存空计划",function()
            local ok,err=planMod:Configure(s.npc,s.part.id,s.draft,s.rerolls)
            if not ok then message(err); return end
            partsPage(s)
        end)}
        if saved and saved.enabled then
            choices[#choices+1]=link("停用此部位",function()
                planMod:SetEnabled(s.npc,s.part.id,false)
                partsPage(s)
            end)
        end
        line(table.concat(choices,"　"))
        line("保存后在原版开始淬体。出现结果时，点开选卡窗口自动选择。")
    elseif s.mode=="rerolls" then
        window:SetTitle("每次选词条的重抽上限")
        line("本存档所有计划共用，随当前计划一起保存。")
        local choices={}
        for count=0,3 do
            choices[#choices+1]=link(count.." 次",function() s.rerolls=count;back("edit") end)
        end
        line(table.concat(choices,"　"));line(link("返回",function() back("edit") end))
    elseif s.mode=="labels" then
        window:SetTitle("选择词条 · "..displayPart(s.part))
        line(link("返回计划",function() s.labelPage=s.page;back("edit") end).."　所选淬体方法和精华会影响可抽词条")
        if #s.catalog==0 then line("该部位缺少可核对的词条定义。") end
        local present,groups={},{}
        for _,t in ipairs(s.draft) do
            present[t.id]=true
            local info=service("ACSQuenchCatalog"):Get(t.id)
            if info and info.group and info.group~="" then groups[info.group]=info.name end
        end
        paginate(#s.catalog,perPage,function(i)
            local item=s.catalog[i]
            if present[item.id] then line(escape(item.name).."　已添加")
            elseif groups[item.group] then line(escape(item.name).."　与"..escape(groups[item.group]).."互斥")
            else
                line(link(item.name.."　上限 "..item.max,function()
                    s.draft[#s.draft+1]={id=item.id,level=item.max}
                    s.labelPage=s.page
                    s.target=#s.draft
                    s.digits=tostring(item.max)
                    s.replaceDigits=true
                    s.editPage=math.ceil(s.target/math.max(2,perPage-2))
                    back("level")
                end))
            end
        end)
    elseif s.mode=="level" then
        local t=s.draft[s.target]
        local info=service("ACSQuenchCatalog"):Get(t.id)
        window:SetTitle("目标层数 · "..info.name)
        local maximum=info.max
        line("最终累计层数　"..escape(s.digits).."　/　上限 "..maximum)
        for _,keys in ipairs({{1,2,3,4,5},{6,7,8,9,0}}) do
            local buttons={}
            for _,digit in ipairs(keys) do
                buttons[#buttons+1]=link(" "..digit.." ",function()
                    local nextDigits=(s.replaceDigits and "" or s.digits)..digit
                    if tonumber(nextDigits)<=maximum then s.digits=nextDigits; s.replaceDigits=false end
                end)
            end
            line(table.concat(buttons,"　"))
        end
        line(link("退一位",function() s.digits=s.digits:sub(1,-2);s.replaceDigits=false end).."　"..
            link("设为上限",function() s.digits=tostring(maximum);s.replaceDigits=true end))
        local function keep()
            local v=tonumber(s.digits)
            if not v or v<1 or v>maximum then message("请输入 1 到 "..maximum.." 之间的层数。");return false end
            t.level=v
            return true
        end
        local order={}
        if s.target>1 then order[#order+1]=link("优先级上移",function()
            if not keep() then return end
            local j=s.target;s.draft[j-1],s.draft[j]=s.draft[j],s.draft[j-1];s.target=j-1
        end) end
        if s.target<#s.draft then order[#order+1]=link("优先级下移",function()
            if not keep() then return end
            local j=s.target;s.draft[j+1],s.draft[j]=s.draft[j],s.draft[j+1];s.target=j+1
        end) end
        line("当前优先级 "..s.target.."　"..table.concat(order,"　"))
        line(link("确定",function() if keep() then back("edit",s.editPage) end end).."　"..
            link("移除此目标",function() table.remove(s.draft,s.target);back("edit",s.editPage) end))
    end
    s.actions=actions
    window:SetHtml("<font size='20'>"..table.concat(lines,"<br>").."</font>")
end

local function bind(w)
    function w:OnInit()
        if session then
            local ok,height=pcall(realSize,self)
            if ok then session.height=height end
        end
    end
    function w:OnShown()
        local ok,height=pcall(realSize,self)
        if session and ok then session.height=height end
        render()
    end
    function w:OnObjectEvent(kind,obj,context)
        if kind~="onClickLink" or not session then return end
        local rev,i=tostring(context.data):match("^(%d+)_(%d+)$")
        if tonumber(rev)~=session.revision then return end
        local fn=session.actions[tonumber(i)]
        if fn then fn(); render() end
    end
end

function editor:ShowFor(npc,parts)
    local simple=service("SimpleWindow")
    if not simple or not simple.CreateWindow then return false end
    if not window then
        local key="ACSQuenchEditor"
        local existing=simple:GetWindow(key)
        if existing then
            -- Some releases dispose windows on map exit while retaining both Lua registries.
            local ok,expired=pcall(function() return not existing.window or existing.window.isDisposed end)
            if ok and expired then
                if simple.tbWindow and simple.tbWindow[key]==existing then simple.tbWindow[key]=nil end
                if simple.tbWindowClass and simple.tbWindowClass[key]==existing then simple.tbWindowClass[key]=nil end
                existing=nil
            end
        end
        window=existing or simple:CreateWindow(key)
        if not window then return false end
        bind(window)
    end
    session={npc=npc,parts=parts,revision=0,height=430}
    partsPage(session)
    window:Show()
    render()
    return true
end
function editor:Close()
    session=nil
    if window then pcall(function() window:Hide() end) end
    window=nil
end
