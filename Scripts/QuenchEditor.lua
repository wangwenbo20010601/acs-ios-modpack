local editor=GameMain:GetMod("ACSQuenchEditor")
local session
local render

local function service(name) return GameMain:GetMod(name,true) end
local function displayPart(part) return part.name or part.id end

local function remainingCards(s)
    local engine=service("ACSQuenchGame")
    return s.draft and engine and engine.Remaining and engine:Remaining(s.npc.ID,s.draft.part.id) or 0
end

local function refreshProgress(s,draft)
    local engine=service("ACSQuenchGame")
    local ok,levels=pcall(function() return engine and engine:Levels(s.npc,draft.part.id) end)
    draft.levels=ok and type(levels)=="table" and levels or nil
end

local function refreshCatalogue(draft)
    local part=draft.part
    local ok,rows=pcall(function()
        return service("ACSQuenchCatalog"):List(part.partName or part.id,part.kind,part.baseCache)
    end)
    draft.catalogue=ok and type(rows)=="table" and rows or {}
end

local function selectPart(s,part)
    local draft=s.drafts[part.id]
    if not draft then
        local saved=service("ACSQuenchPlan"):GetPlan(s.npc.ID,part.id)
        local required=s.secret and s.secret.parts[part.id] or {}
        draft={part=part,saved=saved,targets=saved and saved.targets or {},required=required}
        s.drafts[part.id]=draft
    end
    refreshCatalogue(draft)
    refreshProgress(s,draft)
    s.draft,s.pickPart,s.edit=draft,false,nil
end

local function progress(draft,id)
    return draft.levels and (draft.levels[id] or 0)
end

local function remember(s,fromPicker,q,y)
    if s.confirm then return end
    local menu=service("ACSMobileScrollMenu")
    local _,mainY=menu:Position(s)
    local pickQuery,pickY=menu:Position(s,true)
    if s.draft then s.draft.targetY=(not fromPicker and y) or mainY end
    local pos={query=fromPicker and q or pickQuery,offset=fromPicker and y or pickY}
    if s.pickPart then s.partPosition=pos
    elseif s.draft then s.draft.cataloguePosition=pos end
end

local function removeTarget(s,draft,index)
    local target=table.remove(draft.targets,index)
    if s.edit and s.edit.id==target.id then s.edit=nil end
    draft.dirty=true
end

local function toggleTarget(s,draft,item)
    for i,target in ipairs(draft.targets) do
        if target.id==item.id then removeTarget(s,draft,i);return end
    end
    if item.group and item.group~="" then
        local catalog=service("ACSQuenchCatalog")
        for _,target in ipairs(draft.targets) do
            local other=catalog:Get(target.id)
            if other and other.group==item.group then
                s.note="「"..item.name.."」与「"..other.name.."」互斥。移除已有目标后再添加。"
                return
            end
        end
    end
    local needed=draft.required[item.id]
    draft.targets[#draft.targets+1]={id=item.id,level=needed and needed<=item.max and needed or item.max}
    draft.focusId=item.id
    draft.dirty=true
end

local function applyLevel(s,preset)
    local edit=s.edit
    if not edit then return true end
    local value=preset or (edit.text:match("^%d+$") and tonumber(edit.text))
    if not value or value<1 or value>edit.max then
        s.note="请输入 1 至 "..edit.max.." 的整数。"
        return false
    end
    if edit.target.level~=value then
        edit.target.level=value
        s.draft.dirty=true
    end
    s.edit=nil
    return true
end

local function dirtyDrafts(s)
    local changed={}
    for _,part in ipairs(s.parts) do
        local draft=s.drafts[part.id]
        if draft and (draft.dirty or (draft==s.draft and s.edit and s.edit.text~=tostring(s.edit.target.level))) then
            changed[#changed+1]=draft
        end
    end
    return changed
end

local function savePart(s,draft)
    local plan=service("ACSQuenchPlan")
    local ok,reason=plan:Configure(s.npc,draft.part.id,draft.targets,s.rerolls)
    if not ok then s.note=displayPart(draft.part).." · "..(reason or "未能保存。");return false end
    draft.saved=plan:GetPlan(s.npc.ID,draft.part.id)
    draft.dirty=false
    refreshProgress(s,draft)
    return true
end

local function saveAll(s,close)
    if not applyLevel(s) then return end
    local changed=dirtyDrafts(s)
    for _,draft in ipairs(changed) do
        if not savePart(s,draft) then
            selectPart(s,draft.part)
            return
        end
    end
    if #changed==0 and not service("ACSQuenchPlan"):SetRerolls(s.rerolls) then
        s.note="重抽次数未能保存。"
        return
    end
    if close then editor:Close();return end
    s.note=#changed>0 and ("已保存 "..#changed.." 个部位。") or "已保存全局重抽上限。"
end

render=function(s)
    if s~=session then return false end
    local view={}
    s.view=view
    local function active() return session==s and s.view==view end
    local function dispatch(fn,fromPicker)
        return function(q,y)
            if not active() then return end
            remember(s,fromPicker,q,y)
            s.confirm=nil
            s.view=nil
            s.note=nil
            local ok,err=pcall(fn)
            if not ok then
                print("[淬体设置] "..tostring(err))
                s.note="未能更新淬体设置，请检查当前弟子。"
            end
            if session==s then render(s) end
        end
    end
    local function action(label,fn,enabled)
        return {label=label,run=dispatch(fn),enabled=enabled}
    end
    local plan=service("ACSQuenchPlan")
    local catalogue=service("ACSQuenchCatalog")
    local d=s.draft
    local dirty=dirtyDrafts(s)
    local changedRerolls=s.rerolls~=plan:Rerolls()
    local unsaved=#dirty+(changedRerolls and 1 or 0)
    local remaining=remainingCards(s)
    s.remaining=remaining
    local rows={}
    local chosen={}
    if d then
        for i,target in ipairs(d.targets) do
            local info=catalogue:Get(target.id)
            local name=info and info.name or target.id
            local level=progress(d,target.id)
            local needed=d.required[target.id]
            local detail="当前 "..tostring(level or "—").." / 目标 "..target.level
            if level and level>=target.level then detail=detail.." · 已达标" end
            if needed then detail=detail.." · 秘体需 "..needed end
            if info then detail=detail.." · 上限 "..info.max end
            chosen[target.id]=true
            local function move(delta)
                local j=i+delta
                if j<1 or j>#d.targets then return end
                d.targets[i],d.targets[j]=d.targets[j],d.targets[i]
                d.dirty=true
            end
            rows[i]={id=target.id,label=i.."  "..name,detail=detail,selected=s.edit and s.edit.id==target.id,
                actions={action("改层数",function()
                    if not applyLevel(s) then return end
                    s.edit={id=target.id,target=target,name=name,max=info.max,text=tostring(target.level),
                        needed=needed and needed<=info.max and needed or nil}
                end,info~=nil),
                action("↑",function() move(-1) end,i>1),action("↓",function() move(1) end,i<#d.targets),
                action("删除",function() removeTarget(s,d,i) end)}}
        end
    end

    local pickerRows={}
    local picking=s.pickPart or not d
    local position
    if picking then position=s.partPosition else position=d.cataloguePosition end
    if picking then
        for i,part in ipairs(s.parts) do
            local earlier=s.drafts[part.id]
            local saved=earlier and earlier.saved or plan:GetPlan(s.npc.ID,part.id)
            local state=earlier and earlier.dirty and "未保存"
                or saved and (saved.status=="done" and "已达标" or saved.enabled and "已启用" or "已停用")
            pickerRows[i]={id=part.id,part=part,label=displayPart(part)..(state and " · "..state or ""),
                selected=d and d.part.id==part.id}
        end
    else
        for i,item in ipairs(d.catalogue) do
            local level=progress(d,item.id)
            local needed=d.required[item.id]
            pickerRows[i]={id=item.id,item=item,selected=chosen[item.id],
                label=(chosen[item.id] and "✓ " or "＋ ")..item.name..(needed and " · 需 "..needed.." 层" or ""),
                search=item.name.." "..item.id,
                tooltip="当前 "..tostring(level or "—").." 层 · 上限 "..item.max.." 层"}
        end
    end
    local picker={side="left",fraction=0.38,rows=pickerRows,title=picking and "选择部位" or "词条库",
        empty=picking and "没有可设置的部位" or "未能读取这个部位的词条库",
        searchPrompt=picking and "搜索部位" or "搜索词条",query=position and position.query,offset=position and position.offset,
        choose=function(row,q,y)
            dispatch(function()
                if picking then
                    if applyLevel(s) then selectPart(s,row.part) end
                else
                    toggleTarget(s,d,row.item)
                end
            end,true)(q,y)
        end}
    local catalogueReady=d and #d.catalogue>0
    local status="全局重抽上限 "..s.rerolls.." 次"
    local saveAction=action("保存本部位",function()
        if applyLevel(s) and savePart(s,d) then
            local left=#dirtyDrafts(s)
            s.note=left>0 and ("本部位已保存，另有 "..left.." 个部位未保存。")
                or (#d.targets>0 and "已保存。回原版选精华，点「开始淬体」。" or "已清空本部位，已消耗精华的批次仍会结算。")
        end
    end,catalogueReady==true)
    saveAction.primary=true
    local controls={
        action("重抽 −",function() s.rerolls=math.max(0,s.rerolls-1) end,s.rerolls>0),
        action("重抽 +",function() s.rerolls=math.min(3,s.rerolls+1) end,s.rerolls<3)
    }
    if d and d.saved and d.saved.enabled then
        controls[#controls+1]=action("停用此部位",function()
            if plan:SetEnabled(s.npc,d.part.id,false) then
                d.saved=plan:GetPlan(s.npc.ID,d.part.id)
                s.note="已停用此部位。"
            else s.note="此部位未能停用。" end
        end)
    end
    if d and not catalogueReady and not picking then
        local retry=action("重新读取",function()
            d.cataloguePosition=nil
            refreshCatalogue(d)
            s.note=#d.catalogue>0 and "词条库已加载。点词条加入目标。" or "此部位仍未读到词条。请试试其他部位。"
        end)
        retry.primary=true
        controls[#controls+1]=retry
    elseif d then
        controls[#controls+1]=saveAction
    end
    controls[#controls+1]=action("保存全部（"..unsaved.."）",function() saveAll(s,false) end,unsaved>0)
    local footer={title=status,groups={controls}}
    if s.edit then
        local edit=s.edit
        footer.title=edit.name.." · 1–"..edit.max.." 层"
        footer.input={text=edit.text,placeholder="目标层数",change=function(text)
            if active() and s.edit==edit then edit.text=text end
        end}
        saveAction.primary=false
        local apply=action("应用层数",function() applyLevel(s) end)
        apply.primary=true
        footer.groups={{
            action("取消编辑",function() s.edit=nil end),
            action(edit.needed and "按秘体需求" or "满层",function() applyLevel(s,edit.needed or edit.max) end),
            saveAction,apply
        }}
    end
    if s.confirm then
        local changed={}
        for _,draft in ipairs(dirty) do
            changed[#changed+1]={id=draft.part.id,part=draft.part,label=displayPart(draft.part)}
        end
        if changedRerolls then changed[#changed+1]={id="rerolls",label="全局重抽上限 · "..s.rerolls.." 次"} end
        picker={side="left",fraction=0.38,title="尚未保存（"..unsaved.."）",rows=changed,
            searchPrompt="查找未保存的部位",choose=function(row,q,y)
                dispatch(function()
                    if row.part and applyLevel(s) then selectPart(s,row.part) end
                end,true)(q,y)
            end}
        local finish=action("保存全部并关闭",function() saveAll(s,true) end)
        finish.primary=true
        footer={title="左侧更改尚未保存，关闭前要保存吗？",groups={{
            action("继续编辑",function() end),action("放弃并关闭",function() editor:Close() end),finish}}}
    end
    local name=tostring(s.npc.Name or s.npc.ID)
    local partName=d and displayPart(d.part)
    local focus=d and d.focusId
    local secretTitle=s.secret and (s.secret.name.." · 第"..s.secret.stage.."重")
    if d then d.focusId=nil end
    local ok,why=service("ACSMobileScrollMenu"):Show(s,{
        title="自动淬体计划 · "..name,wide=true,pause=false,rows=rows,active=active,
        listTitle=(partName and "目标词条 · "..partName or "目标词条")
            ..(remaining>0 and (" · 还有 "..remaining.." 张待结算") or ""),
        empty=d and (catalogueReady and "暂无目标\n点左侧词条即可添加" or "此部位暂无可编辑的目标")
            or "先选择一个身体部位",
        offset=not focus and d and d.targetY or nil,focusId=focus,
        rowActions=true,rowActionSlots=4,rowActionWidths={66,32,32,48},rowActionStackWidth=425,picker=picker,footer=footer,
        notice=s.note or (s.confirm and "点左侧部位可继续编辑。")
            or (s.edit and ("输入最终层数 1–"..s.edit.max.."，再点应用或保存。"))
            or (remaining>0 and "清空或停用后，已消耗精华的批次仍会结算。")
            or (d and d.saved and d.saved.message)
            or (picking and (secretTitle and secretTitle.." · 点部位查看需求。" or "点部位查看词条和目标。"))
            or (d and not catalogueReady and "词条暂不可用，可重新读取或更换部位。")
            or (unsaved>0 and "有未保存的设置。")
            or (secretTitle and secretTitle.."。带「需」的词条按秘体层数填入。")
            or "点词条加目标。保存后回原版开始淬体。",
        actions={action(picking and d and "回到词条库" or partName and ("部位 · "..partName) or "选择部位",
            function() if d then s.pickPart=not s.pickPart end end,d~=nil)},
        close=dispatch(function()
            if #dirtyDrafts(s)>0 or s.rerolls~=plan:Rerolls() then s.confirm=true
            else editor:Close() end
        end)
    })
    if not ok then
        editor:Close()
        if why then print("[淬体设置] "..tostring(why)) end
    end
    return ok
end

function editor:ShowFor(npc,parts,partId,secret)
    local menu=service("ACSMobileScrollMenu")
    if not menu or not menu.Show then return false end
    self:Close()
    local s={npc=npc,parts=parts,drafts={},pickPart=true,secret=secret,rerolls=service("ACSQuenchPlan"):Rerolls()}
    session=s
    for _,part in ipairs(parts) do
        if part.id==partId then selectPart(s,part);break end
    end
    if partId and not s.draft then s.note="当前部位不可设置，请从左侧更换部位。" end
    return render(s)
end

function editor:Close()
    local s=session
    session=nil
    local menu=service("ACSMobileScrollMenu")
    if s and menu then menu:Close(s) end
end

function editor:OnRender()
    local s=session
    if not s then return end
    local menu=service("ACSMobileScrollMenu")
    if not menu or (menu.IsOpen and not menu:IsOpen(s)) then self:Close();return end
    if not s.draft or s.edit or s.confirm or s.remaining==remainingCards(s) then return end
    remember(s)
    refreshProgress(s,s.draft)
    s.draft.saved=service("ACSQuenchPlan"):GetPlan(s.npc.ID,s.draft.part.id)
    render(s)
end
