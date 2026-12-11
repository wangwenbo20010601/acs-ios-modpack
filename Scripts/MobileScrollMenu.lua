local menu = GameMain:GetMod("ACSMobileScrollMenu")
local current
local gap = 4

local function make(name)
    return CS.FairyGUI.UIPackage.CreateObject("InGame", name)
end

local function place(obj,x,y,w,h)
    obj:SetXY(x,y)
    obj:SetSize(w,h)
end

local function owns(v)
    if not v.parent then return current==v end
    return current==v.parent and v.parent.page.picker==v.page and v.page~=nil
end

local function active(v)
    local page=(v.parent or v).page
    return owns(v) and (not page.active or page.active())
end

local function close(v)
    if current == v then current = nil end
    if v.win and GameMain.ACSUntrackWindow then GameMain.ACSUntrackWindow(v.win) end
    if v.clock then
        local clock = v.clock
        v.clock = nil
        -- The previous Unity manager can already be gone on scene exit.
        pcall(function() clock:Play(0,true) end)
    end
    if v.win and not v.win.isDisposed then
        if v.win.isShowing then v.win:Hide() end
        v.win:Dispose()
    end
end

function menu:Close(owner)
    if current and current.owner == owner then close(current) end
end

function menu:Position(owner, usePicker)
    if current and current.owner == owner then
        local view = current
        if usePicker then view = current.picker end
        if view and view.page then return view.query, view.scroller.posY end
    end
    return "",0
end

local function invoke(v, fn, ...)
    local ok,err = pcall(fn,...)
    if not ok then world:ShowMsgBox(tostring(err),v.page.title) end
end

local function canTap(v)
    return active(v) and v.win.isShowing and CS.FairyGUI.GRoot.inst:GetTopWindow()==v.win
end

local function tap(v,button,action)
    local pressedPage
    button.onTouchBegin:Add(function() pressedPage=v.page end)
    button.onClick:Add(function()
        local page=pressedPage
        pressedPage=nil
        if canTap(v) and (not page or v.page==page) then action() end
    end)
end

local function requestClose(v)
    if not active(v) then return end
    local page = v.page
    local fn = page.close or page.back
    if fn then invoke(v,fn,v.query,v.scroller.posY) end
    if current == v and v.page == page then close(v) end
end

local function style(field)
    local gui=CS.FairyGUI
    field.autoSize,field.singleLine = gui.AutoSizeType.Shrink,true
    field.verticalAlign = gui.VertAlignType.Middle
end

local function label(name,size,color)
    local field=CS.FairyGUI.GTextField()
    field.name,field.touchable=name,false
    style(field)
    local format=field.textFormat
    format.size,format.color=size,color
    field.textFormat=format
    return field
end

local function font(field,size,bold)
    local format=field.textFormat
    format.size,format.bold=size,bold==true
    field.textFormat=format
end

local function fitButton(button,x,y,w,h)
    place(button,x,y,w,h)
    local background=button:GetChild("n6")
    if background then place(background,0,0,w,h) end
    local field=button:GetTextField()
    if field then place(field,3,0,math.max(1,w-6),h) end
end

local function menuButton(button,x,y,w,h,size)
    if not size then place(button,x,y,w,h);return end
    fitButton(button,x,y,w,h)
    local field=button:GetTextField()
    if not field then return end
    style(field)
    field.align=CS.FairyGUI.AlignType.Center
    font(field,size)
end

local function rowButton()
    local button=make("ItemTextOnly_help").asButton
    local modes=CS.FairyGUI.ButtonMode
    if modes then button.mode=modes.Check end
    -- Only the row model may select one of these recycled controls.
    button.changeStateOnClick=false
    return button
end

local function compactButton(name)
    local gui=CS.FairyGUI
    local button=make("WndBnt3_Freesize").asButton
    button.name=name
    local field=button:GetTextField()
    if field then
        style(field)
        field.align=gui.AlignType.Center
        local format=field.textFormat
        format.size=16
        field.textFormat=format
    end
    return button
end

local function texture(def)
    local ok,path = pcall(function() return def:GetTexPath(0) end)
    if ok and type(path)=="string" and path~="" then return path end
    if type(def.TexPath)=="string" then
        local first=def.TexPath:match("^%s*([^;]+)")
        if first then return first:gsub("\\","/"):match("^%s*(.-)%s*$") end
    end
end

local function iconFor(v, slot, row)
    local def=row.iconDef
    if not def and v.page.iconDef then def=v.page.iconDef(row) end
    if not def then return false end
    local path=v.paths[def]
    if path==nil then
        path=texture(def) or false
        v.paths[def]=path
    end
    if not path then return false end
    if not slot.icon then
        local gui=CS.FairyGUI
        local loader=gui.UIObjectFactory.NewObject(gui.ObjectType.Loader).asLoader
        slot.icon=loader
        loader.name,loader.touchable,loader.visible="ACSScrollIcon",false,false
        loader.fill=gui.FillType.Scale
        slot.btn:AddChild(loader)
    end
    place(slot.icon,6,4,v.rowHeight-8,v.rowHeight-8)
    slot.icon.url=path
    slot.icon.color=def.Color or CS.UnityEngine.Color.white
    slot.icon.visible=true
    return true
end

local function rowTap(v,slot,button,fn)
    local pressed
    button.onTouchBegin:Add(function()
        pressed=nil
        if active(v) then
            pressed={row=slot.row,generation=v.generation,y=v.scroller.scrollingPosY}
            v.gesture=pressed
        end
    end)
    button.onClick:Add(function()
        local press=pressed
        pressed=nil
        if not press or press~=v.gesture then return end
        v.gesture=nil
        if not canTap(v) or not slot.row or not slot.btn.visible or not button.visible then return end
        if press.row~=slot.row or press.generation~=v.generation or press.moved then return end
        fn()
    end)
end

local function newSlot(v)
    if not v.page.rowActions then
        local button=rowButton()
        local slot={btn=button,field=button:GetTextField()}
        slot.fontSize=slot.field.textFormat.size or 18
        v.content:AddChild(button)
        style(slot.field)
        slot.field.align=CS.FairyGUI.AlignType.Left
        rowTap(v,slot,button,function()
            invoke(v,v.page.choose,slot.row,v.query,v.scroller.posY)
        end)
        return slot
    end
    local gui=CS.FairyGUI
    local row=gui.GComponent()
    row.name="ACSScrollActionRow"
    v.content:AddChild(row)
    local backdrop=rowButton()
    backdrop.name,backdrop.title,backdrop.touchable="ACSScrollRowBackdrop","",false
    row:AddChild(backdrop)
    local colors=CS.UnityEngine.Color
    local title=label("ACSScrollRowTitle",18,colors.black)
    local detail=label("ACSScrollRowDetail",14,colors.black)
    row:AddChild(title)
    row:AddChild(detail)
    local slot={btn=row,backdrop=backdrop,field=title,detail=detail,buttons={}}
    for i=1,3 do
        local button=compactButton("ACSScrollRowAction"..i)
        row:AddChild(button)
        slot.buttons[i]=button
        rowTap(v,slot,button,function()
            local actions=slot.row.actions
            local action=actions and actions[i]
            if action and action.enabled~=false and action.run then
                invoke(v,action.run,v.query,v.scroller.posY)
            end
        end)
    end
    return slot
end

local function bindActions(v,slot,row,width)
    local rowHeight=v.rowHeight
    local actionList=row.actions or {}
    local buttonWidth=math.max(1,math.min(v.large and 168 or 118,math.floor((width-24)*0.18)))
    local left=width-8
    for i=#slot.buttons,1,-1 do
        local button,action=slot.buttons[i],actionList[i]
        button.visible=action~=nil
        if action then
            button.title,button.grayed=action.label,action.enabled==false
            button.touchable=action.enabled~=false
            left=left-buttonWidth
            menuButton(button,left,5,buttonWidth,rowHeight-10,v.large and 23 or 16)
            left=left-5
        else
            button.touchable=false
            button:SetXY(0,0)
        end
    end
    place(slot.backdrop,0,0,width,rowHeight)
    slot.backdrop.selected=row.selected==true
    local skin=slot.backdrop:GetChild("n109")
    if skin then place(skin,0,0,width,rowHeight) end
    local textWidth=math.max(1,left-17)
    slot.field.text,slot.detail.text=row.label,row.detail or ""
    font(slot.field,v.large and 25 or 18,row.selected)
    font(slot.detail,v.large and 19 or 14)
    local hasDetail=slot.detail.text~=""
    local split=math.floor(rowHeight*0.54)
    place(slot.field,10,hasDetail and 2 or 0,textWidth,hasDetail and split-2 or rowHeight)
    place(slot.detail,10,split,textWidth,rowHeight-split-3)
    slot.detail.visible=hasDetail
end

local function bind(v,slot,row,x,y)
    local button,width,rowHeight=slot.btn,v.cellWidth,v.rowHeight
    if slot.x~=x or slot.y~=y or slot.width~=width or slot.height~=rowHeight then
        place(button,x,y,width,rowHeight)
        slot.x,slot.y,slot.height=x,y,rowHeight
    end
    button.visible=true
    if slot.row==row and slot.width==width and slot.generation==v.generation then return end
    slot.row,slot.width,slot.generation=row,width,v.generation
    if v.page.rowActions then bindActions(v,slot,row,width);return end
    button.title=row.label
    button.selected=row.selected==true
    font(slot.field,v.large and 24 or slot.fontSize,row.selected)
    if slot.icon then slot.icon.visible=false end
    local ok,painted=pcall(iconFor,v,slot,row)
    local left=ok and painted and rowHeight+3 or 10
    if slot.icon and not (ok and painted) then
        slot.icon.visible=false
        pcall(function() slot.icon.url=nil end)
    end
    place(slot.field,left,0,math.max(1,width-left-7),rowHeight)
end

-- Keep only the viewport and its two overscan lines alive. The tiny extent
-- object gives the native ScrollPane its complete, touch-scrollable height.
local function visibleRows(v, y)
    if v.updating or not owns(v) or not v.matches then return end
    local scroll=v.scroller
    local gesture=v.gesture
    if gesture and math.abs(y-gesture.y)>6 then gesture.moved=true end
    local inner=math.max(1,math.floor(scroll.viewWidth))
    local cols=v.page.grid and math.max(1,math.min(5,math.floor((inner+gap)/174))) or 1
    v.viewportWidth=inner
    v.cellWidth=math.max(1,math.floor((inner-(cols-1)*gap)/cols))
    local rowHeight=v.rowHeight
    local pitch=rowHeight+gap
    local lines=math.ceil(#v.matches/cols)
    local height=math.max(1,lines*pitch-gap)

    -- Invisible FairyGUI children may still contribute to native bounds.
    local first=math.max(0,math.floor(math.min(y,math.max(0,height-scroll.viewHeight))/pitch)-1)
    local last=math.min(lines-1,first+math.ceil(scroll.viewHeight/pitch)+2)
    if first==v.first and last==v.last and cols==v.cols and v.cellWidth==v.renderWidth and v.drawn==v.generation then return end
    v.first,v.last,v.cols,v.renderWidth,v.drawn=first,last,cols,v.cellWidth,v.generation
    v.updating=true
    v.extent:SetXY(0,height-1)
    local used=0
    for index=first*cols+1, math.min(#v.matches,(last+1)*cols) do
        used=used+1
        local slot=v.slots[used]
        if not slot then slot=newSlot(v);v.slots[used]=slot end
        bind(v,slot,v.matches[index],((index-1)%cols)*(v.cellWidth+gap),math.floor((index-1)/cols)*pitch)
    end
    for i=used+1,#v.slots do
        local slot=v.slots[i]
        if slot.btn.visible then
            slot.row=nil
            slot.btn.visible=false
            slot.btn:SetXY(0,0)
            slot.x,slot.y=nil,nil
        end
    end
    v.content:EnsureBoundsCorrect()
    v.updating=false
end

local function filter(v,offset,focusId)
    local searchable=v.page.searchable==true or (v.parent and v.page.searchable~=false)
    local q=(searchable and v.search.text or "") or ""
    v.query=q
    local needle=q:lower()
    local matches={}
    for _,row in ipairs(v.page.rows) do
        local found=needle==""
        if not found then
            if row.search~=nil then found=tostring(row.search):lower():find(needle,1,true)
            else found=row.label:lower():find(needle,1,true) or tostring(row.id or ""):lower():find(needle,1,true) end
        end
        if found then matches[#matches+1]=row end
    end
    v.matches=matches
    v.generation=v.generation+1
    v.empty.visible=#matches==0
    if v.clear then v.clear.grayed=q=="" end
    if offset==nil and focusId~=nil then
        for i,row in ipairs(matches) do
            if row.id==focusId then
                local pitch=v.rowHeight+gap
                offset=math.max(0,(i-1)*pitch-math.floor((v.scroller.viewHeight-v.rowHeight)/2))
                break
            end
        end
    end
    visibleRows(v,offset or 0)
    v.scroller:SetPosY(offset or 0,false)
end

local function bounds()
    local root=CS.FairyGUI.GRoot.inst
    local screen=CS.UnityEngine.Screen
    if screen and screen.width>0 and screen.height>0 then
        local a=screen.safeArea
        if a and a.width>0 and a.height>0 then
            return math.floor(a.x*root.width/screen.width),math.floor((screen.height-a.y-a.height)*root.height/screen.height),
                math.floor(a.width*root.width/screen.width),math.floor(a.height*root.height/screen.height)
        end
    end
    return 0,0,math.floor(root.width),math.floor(root.height)
end

local function layoutPicker(v,x,y,w,h)
    local page=v.page
    place(v.pane,x,y,w,h)
    local header=v.large and 37 or 27
    local input=v.large and 41 or 30
    local closeW=page.close and math.min(v.large and 90 or 59,math.floor(w*0.35)) or 0
    v.back.visible=page.close~=nil
    if v.back.visible then menuButton(v.back,w-closeW,0,closeW,header,v.large and 22 or 16) end
    v.title.text=page.title
    font(v.title,v.large and 24 or 17)
    place(v.title,4,0,math.max(1,w-closeW-7),header)
    local top=header+4
    local searchable=page.searchable~=false
    v.searchBar.visible=searchable
    if searchable then
        place(v.searchBar,0,top,w,input)
        place(v.search,7,0,math.max(1,w-14),input)
        if v.large then font(v.search,23) end
        top=top+input+4
    end
    local body=math.max(1,h-top)
    place(v.content,0,top,w,body)
    place(v.empty,0,top,w,math.min(body,v.rowHeight))
end

local function layout(v,x,y,w,h)
    local page=v.page
    v.x,v.y,v.w,v.h=x,y,w,h
    local large=page.large==true
    v.large,v.rowHeight=large,large and 62 or 46
    local width=math.min((large or page.grid) and w or page.wide and 1100 or 760,math.max(1,w-(large and 12 or 20)))
    local height=math.min((large or page.grid or page.wide) and h or 595,math.max(1,h-(large and 12 or 22)))
    v.win:SetSize(width,height)
    v.pane:SetSize(width,height)
    place(v.frame,0,0,width,height)
    place(v.title,64,large and 8 or 18,math.max(1,width-128),large and 45 or 33)
    font(v.title,large and 32 or v.titleSize)
    if v.xButton then place(v.xButton,width-54,4,45,40) end
    v.win:SetXY(x+math.floor((w-width)/2),y+math.floor((h-height)/2))
    local left,top=16,math.min(large and 56 or 59, math.floor(height/6))
    local controls=page.actions or {}
    local hasCommands=#controls>0
    local toolbarH=math.max(26,math.min(large and 49 or 38, math.floor(height/8)))
    local controlFont=large and 24 or nil
    -- Return/search occupy the first row. Extra actions use their own strip.
    local backW=math.min(large and 125 or 96,math.floor(width/4))
    menuButton(v.back,left,top,backW,toolbarH,controlFont)
    v.back.visible=page.back~=nil
    local start=page.back and left+backW+6 or left
    v.searchBar.visible,v.clear.visible=page.searchable==true,page.searchable==true
    if page.searchable then
        local cw=math.min(large and 96 or 70,math.floor(width/5))
        local bw=math.max(1,width-start-left-cw-6)
        place(v.searchBar,start,top,bw,toolbarH)
        place(v.search,8,0,math.max(1,bw-16),toolbarH)
        if large then font(v.search,23) end
        menuButton(v.clear,start+bw+6,top,cw,toolbarH,controlFont)
    end
    if page.back or page.searchable then top=top+toolbarH+5 end
    if hasCommands then
        local cw=math.max(1,math.floor((width-2*left-(#controls-1)*gap)/#controls))
        for i,action in ipairs(controls) do
            local btn=v.commands[i]
            if not btn then
                btn=make("WndBnt3").asButton
                v.pane:AddChild(btn)
                local index=i
                tap(v,btn,function()
                    if v.page.actions and v.page.actions[index] then
                        invoke(v,v.page.actions[index].run,v.query,v.scroller.posY)
                    end
                end)
                v.commands[i]=btn
            end
            btn.title,btn.visible=action.label,true
            menuButton(btn,left+(i-1)*(cw+gap),top,cw,toolbarH,controlFont)
        end
        top=top+toolbarH+5
    end
    for i=#controls+1,#v.commands do v.commands[i].visible=false end
    v.note.visible=page.notice~=nil and page.notice~=""
    if v.note.visible then
        v.note.text=page.notice
        font(v.note,large and 22 or v.noteSize)
        local noticeHeight=large and math.min(34,toolbarH) or toolbarH
        place(v.note,left,top,width-2*left,noticeHeight)
        top=top+noticeHeight+3
    end
    local bottom=math.max(1,height-top-15)
    local body=math.max(1,width-2*left)
    place(v.background,left-4,top-2,body+8,bottom+4)
    if page.picker then
        local gutter=10
        local fraction=page.picker.fraction or 0.36
        local pickerW=math.max(1,math.min(large and 560 or 302,math.floor(body*fraction)))
        body=math.max(1,body-pickerW-gutter)
        v.picker.large,v.picker.rowHeight=large,v.rowHeight
        layoutPicker(v.picker,left+body+gutter,top,pickerW,bottom)
    end
    place(v.content,left,top,body,bottom)
    place(v.empty,left,top,body,math.min(bottom,v.rowHeight))
end

local function buildScroller(v)
    local gui,pane=CS.FairyGUI,v.pane
    v.content=make("RichTextHelp").asCom
    v.content.name,v.content.opaque="ACSScrollContent",true
    pane:AddChild(v.content)
    v.content:GetChild("title").visible=false
    v.scroller=assert(v.content.scrollPane,"未找到游戏滚动区域")
    v.scroller.touchEffect=true
    v.extent=gui.GComponent()
    v.extent.name,v.extent.touchable="ACSScrollExtent",false
    v.extent:SetSize(1,1)
    v.content:AddChild(v.extent)
    v.empty=label("ACSScrollEmpty",18,CS.UnityEngine.Color.black)
    v.empty.text,v.empty.align="没有匹配的条目",gui.AlignType.Center
    pane:AddChild(v.empty)
    v.scroller.onScroll:Add(function()
        if owns(v) then visibleRows(v,v.scroller.scrollingPosY) end
    end)
end

local function pickerFor(v)
    if v.picker then return v.picker end
    local gui=CS.FairyGUI
    local sub={parent=v,win=v.win,pane=gui.GComponent(),slots={},paths={},generation=0}
    v.picker=sub
    sub.pane.name,sub.pane.opaque="ACSScrollPicker",true
    v.pane:AddChild(sub.pane)
    buildScroller(sub)
    sub.title=label("ACSScrollPickerTitle",17,CS.UnityEngine.Color.black)
    sub.pane:AddChild(sub.title)
    sub.back=compactButton("ACSScrollPickerClose")
    sub.back.title="收起"
    sub.pane:AddChild(sub.back)
    tap(sub,sub.back,function()
        if sub.page.close then invoke(sub,sub.page.close,sub.query,sub.scroller.posY) end
    end)
    sub.searchBar=make("InputTextField").asCom
    sub.searchBar.name="ACSScrollPickerSearch"
    sub.pane:AddChild(sub.searchBar)
    local dice=sub.searchBar:GetChild("n2")
    if dice then dice.visible=false end
    sub.search=sub.searchBar:GetChild("title").asTextInput
    sub.search.promptText="搜索地点"
    sub.search.onChanged:Add(function()
        if active(sub) and not sub.changing then filter(sub,0) end
    end)
    return sub
end

local function build(v)
    local gui=CS.FairyGUI
    v.win=gui.Window()
    local pane=make("WindowSelectCommon").asCom
    v.pane,v.win.contentPane=pane,pane
    v.win.modal=true
    for i=0,pane.numChildren-1 do
        local c=pane:GetChildAt(i)
        -- These three stock controls belong to the authored n40 GGroup.
        -- Detach them before hiding the stock layout and its controller rows.
        if c.name=="frame" or c.name=="n30" or c.name=="n34" then c.group=nil end
        c.visible=c.name=="frame" or c.name=="n30"
    end
    v.frame=pane:GetChild("frame").asCom
    v.title=v.frame:GetChild("title")
    style(v.title)
    v.titleSize=v.title.textFormat.size or 24
    v.title.align=gui.AlignType.Center
    v.background=pane:GetChild("n30")
    v.xButton=v.frame:GetChild("n5") or v.frame:GetChild("closeButton")
    if v.xButton then v.xButton.onClick:Add(function() requestClose(v) end) end
    buildScroller(v)
    v.searchBar=make("InputTextField").asCom
    v.searchBar.name="ACSScrollSearch"
    pane:AddChild(v.searchBar)
    local dice=v.searchBar:GetChild("n2")
    if dice then dice.visible=false end
    v.search=v.searchBar:GetChild("title").asTextInput
    v.search.promptText="搜索"
    v.search.onChanged:Add(function() if active(v) and not v.changing then filter(v,0) end end)
    v.back=make("WndBnt3").asButton
    v.back.name,v.back.title="ACSScrollBack","返回上级"
    pane:AddChild(v.back)
    tap(v,v.back,function()
        if v.page.back then invoke(v,v.page.back,v.query,v.scroller.posY) end
    end)
    v.clear=make("WndBnt3").asButton
    v.clear.name,v.clear.title="ACSScrollClear","清空"
    pane:AddChild(v.clear)
    tap(v,v.clear,function()
        if v.query~="" then
            v.changing=true
            v.search.text=""
            v.changing=false
            filter(v,0)
        end
    end)
    v.note=pane:GetChild("n34").asTextField
    style(v.note)
    v.noteSize=v.note.textFormat.size or 18
    if GameMain.ACSTrackWindow then GameMain.ACSTrackWindow(v.win,function() close(v) end) end
end

function menu:Show(owner,page)
    assert(owner and page and page.rows and (page.choose or page.rowActions),"缺少滚动菜单内容")
    local v=current
    if v and (v.owner~=owner or v.win.isDisposed or not v.win.isShowing
        or (v.page.rowActions==true)~=(page.rowActions==true)) then close(v);v=nil end
    local ok,err=pcall(function()
        if not v then
            v={owner=owner,slots={},commands={},paths={},generation=0}
            current=v
            v.page=page
            build(v)
        end
        v.page,v.matches=page,nil
        v.changing=true
        v.search.text=page.query or ""
        v.search.promptText=page.searchPrompt or "搜索"
        v.changing=false
        v.title.text=page.title
        if page.picker then
            local picker=pickerFor(v)
            picker.page,picker.matches=page.picker,nil
            picker.pane.visible=true
            picker.changing=true
            picker.search.text=page.picker.query or ""
            picker.search.promptText=page.picker.searchPrompt or "搜索地点"
            picker.changing=false
        elseif v.picker then
            v.picker.page,v.picker.matches=nil,nil
            v.picker.pane.visible=false
        end
        layout(v,bounds())
        if not v.win.isShowing then v.win:Show() end
        filter(v,page.offset,page.focusId)
        if page.picker then filter(v.picker,page.picker.offset) end
        if page.pause==false and v.clock then
            local clock=v.clock
            v.clock=nil
            clock:Play(0,true)
        elseif page.pause~=false and not v.clock then
            local manager=CS.XiaWorld.MainManager
            local clock=manager and manager.Instance
            if clock then
                clock:Pause(true)
                v.clock=clock
            end
        end
    end)
    if not ok then close(v);return false,tostring(err) end
    return true
end

function menu:OnRender()
    local v=current
    if not v then return end
    if not active(v) or v.win.isDisposed then close(v);return end
    if not v.win.isShowing then requestClose(v);return end
    local x,y,w,h=bounds()
    local picker=v.page.picker and v.picker
    if x~=v.x or y~=v.y or w~=v.w or h~=v.h then
        local offset=v.scroller.posY
        local pickerOffset=picker and picker.scroller.posY
        layout(v,x,y,w,h)
        visibleRows(v,offset)
        v.scroller:SetPosY(offset,false)
        if picker then
            visibleRows(picker,pickerOffset)
            picker.scroller:SetPosY(pickerOffset,false)
        end
        return
    end
    -- A stock scrollbar can change the usable width after deferred layout.
    if v.viewportWidth~=math.max(1,math.floor(v.scroller.viewWidth)) then
        visibleRows(v,v.scroller.scrollingPosY)
    end
    if picker and picker.viewportWidth~=math.max(1,math.floor(picker.scroller.viewWidth)) then
        visibleRows(picker,picker.scroller.scrollingPosY)
    end
end

function menu:OnLeave() if current then close(current) end end
