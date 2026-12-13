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

local function disposed(v)
    return not v.pane or v.pane.isDisposed or (v.win and v.win.isDisposed)
end

local function showing(v)
    if disposed(v) then return false end
    if v.dock then return v.pane.parent==CS.FairyGUI.GRoot.inst end
    return v.win and v.win.isShowing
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
    elseif v.dock and v.pane and not v.pane.isDisposed then
        v.pane:Dispose()
    end
end

function menu:Close(owner)
    if current and current.owner == owner then close(current) end
end

function menu:IsOpen(owner)
    return current~=nil and current.owner==owner and showing(current)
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
    local host=v.parent or v
    if not active(v) or not showing(host) then return false end
    local root=CS.FairyGUI.GRoot.inst
    if host.dock then return not root.hasModalWindow and not root.hasAnyPopup end
    return root:GetTopWindow()==host.win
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

local function paintIcon(v,slot,row)
    if slot.icon then slot.icon.visible=false end
    if not row.iconDef and not v.page.iconDef and not slot.icon then return end
    local ok,painted=pcall(iconFor,v,slot,row)
    if ok and painted then return v.rowHeight+3 end
    if slot.icon then pcall(function() slot.icon.url=nil end) end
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
    rowTap(v,slot,backdrop,function()
        if v.page.tapRow then invoke(v,v.page.choose,slot.row,v.query,v.scroller.posY) end
    end)
    for i=1,(v.page.rowActionSlots or 3) do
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
    local widths=v.page.rowActionWidths
    local buttonWidth=math.max(1,math.min(v.large and 168 or 118,math.floor((width-24)*0.18)))
    local left=width-8
    local actionsY,actionsH=5,rowHeight-10
    if v.stackedActions then
        actionsH=27
        actionsY=rowHeight-actionsH-3
        buttonWidth=math.max(1,math.floor((width-12-4*(#slot.buttons-1))/#slot.buttons))
    end
    for i=#slot.buttons,1,-1 do
        local button,action=slot.buttons[i],actionList[i]
        button.visible=action~=nil
        if action then
            button.title,button.grayed=action.label,action.enabled==false
            button.touchable=action.enabled~=false
            local w=not v.stackedActions and widths and widths[i] or buttonWidth
            left=left-w
            menuButton(button,left,actionsY,w,actionsH,v.large and 23 or 16)
            left=left-4
        else
            button.touchable=false
            button:SetXY(0,0)
        end
    end
    place(slot.backdrop,0,0,width,rowHeight)
    slot.backdrop.selected=row.selected==true
    slot.backdrop.touchable=v.page.tapRow==true
    local skin=slot.backdrop:GetChild("n109")
    if skin then place(skin,0,0,width,rowHeight) end
    local inset=8
    if v.stackedActions then
        if slot.icon then slot.icon.visible=false end
    else
        inset=paintIcon(v,slot,row) or inset
    end
    local textWidth=math.max(1,(v.stackedActions and width-7 or left)-inset-5)
    local textHeight=v.stackedActions and actionsY or rowHeight
    slot.field.text,slot.detail.text=row.label,row.detail or ""
    font(slot.field,v.large and 25 or 18,row.selected)
    font(slot.detail,v.large and 19 or 14)
    local hasDetail=slot.detail.text~=""
    local split=math.floor(textHeight*0.54)
    place(slot.field,inset,hasDetail and 1 or 0,textWidth,hasDetail and split-1 or textHeight)
    place(slot.detail,inset,split,textWidth,textHeight-split-2)
    slot.detail.visible=hasDetail
end

local function bind(v,slot,row,x,y)
    local button,width,rowHeight=slot.btn,v.cellWidth,v.rowHeight
    local sameHeight=slot.height==rowHeight
    if slot.x~=x or slot.y~=y or slot.width~=width or slot.height~=rowHeight then
        place(button,x,y,width,rowHeight)
        slot.x,slot.y,slot.height=x,y,rowHeight
    end
    button.visible=true
    if sameHeight and slot.row==row and slot.width==width and slot.generation==v.generation then return end
    slot.row,slot.width,slot.generation=row,width,v.generation
    if v.page.rowActions then bindActions(v,slot,row,width);return end
    button.title,button.tooltips=row.label,row.tooltip
    button.selected=row.selected==true
    font(slot.field,v.large and 24 or slot.fontSize,row.selected)
    local left=paintIcon(v,slot,row) or 10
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
    if first==v.first and last==v.last and cols==v.cols and v.cellWidth==v.renderWidth and v.renderHeight==v.rowHeight and v.drawn==v.generation then return end
    v.renderHeight=v.rowHeight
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
    v.empty.text=needle=="" and v.page.empty or "没有匹配的条目"
    v.empty.singleLine=not v.empty.text:find("\n",1,true)
    v.empty.visible=#matches==0 and not (v.dock and v.page.picker)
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
    local header=v.compact and 23 or (v.large and 37 or 27)
    local input=v.compact and 25 or (v.large and 41 or 30)
    local closeW=page.close and math.min(v.large and 90 or 59,math.floor(w*0.35)) or 0
    v.back.visible=page.close~=nil
    if v.back.visible then menuButton(v.back,w-closeW,0,closeW,header,v.large and 22 or 16) end
    local actionW=0
    if page.action then
        if not v.actionButton then
            local button=compactButton("ACSScrollPickerAction")
            v.pane:AddChild(button)
            tap(v,button,function()
                local action=v.page.action
                if action and action.enabled~=false then invoke(v,action.run,v.query,v.scroller.posY) end
            end)
            v.actionButton=button
        end
        actionW=math.min(v.large and 156 or 114,math.floor((w-closeW)*0.58))
        v.actionButton.title,v.actionButton.visible=page.action.label,true
        v.actionButton.grayed=page.action.enabled==false
        menuButton(v.actionButton,w-closeW-actionW-(closeW>0 and gap or 0),0,actionW,header,v.large and 21 or 16)
    elseif v.actionButton then
        v.actionButton.visible=false
    end
    v.title.text=page.title
    font(v.title,v.large and 24 or 17)
    v.title.visible=not page.categories
    local top=page.categories and 0 or header+4
    local searchable=page.searchable~=false
    local inlineSearch=v.inlineSearch and searchable and closeW==0 and actionW==0 and w>=118
    local titleWidth=math.max(1,w-closeW-actionW-9)
    if inlineSearch then titleWidth=math.min(78,math.floor(w*0.36)) end
    place(v.title,4,0,titleWidth,header)
    v.searchBar.visible=searchable
    if searchable then
        local searchX=inlineSearch and (titleWidth+7) or 0
        local searchWidth=math.max(1,w-searchX)
        local searchHeight=inlineSearch and header or input
        place(v.searchBar,searchX,inlineSearch and 0 or top,searchWidth,searchHeight)
        place(v.search,7,0,math.max(1,searchWidth-14),searchHeight)
        if v.large then font(v.search,23) end
        if not inlineSearch then top=top+input+4 end
    end
    local body=math.max(1,h-top)
    place(v.content,0,top,w,body)
    place(v.empty,0,top,w,math.min(body,v.rowHeight))
end

local function layoutCommands(v,left,top,width,height,size,columns)
    local controls=v.page.actions or {}
    local cw=math.max(1,math.floor((width-(columns-1)*gap)/columns))
    for i,action in ipairs(controls) do
        local btn=v.commands[i]
        if not btn then
            btn=make("WndBnt3").asButton
            v.pane:AddChild(btn)
            local index=i
            tap(v,btn,function()
                local slot=v.page.actions and v.page.actions[index]
                if slot and slot.enabled~=false then invoke(v,slot.run,v.query,v.scroller.posY) end
            end)
            v.commands[i]=btn
        end
        btn.title,btn.visible=action.label,true
        btn.grayed=action.enabled==false
        menuButton(btn,left+((i-1)%columns)*(cw+gap),top+math.floor((i-1)/columns)*(height+5),cw,height,size)
    end
    for i=#controls+1,#v.commands do v.commands[i].visible=false end
    return top+math.ceil(#controls/columns)*(height+5)
end

local layoutFooter

local function footerMetrics(footer,width,lineHeight,buttonHeight,compact,inline)
    if not footer then return 0,0,0 end
    local detail=footer.detail or ""
    local detailHeight=0
    if detail~="" then
        local lines=math.ceil(((utf8 and utf8.len(detail)) or #detail)*15/math.max(1,width-4))
        detailHeight=lineHeight*math.min(compact and 1 or 2,lines)
    end
    local titleHeight=footer.input and math.max(lineHeight,buttonHeight) or lineHeight
    if inline then
        return math.max(titleHeight,buttonHeight)+4,0,math.max(titleHeight,buttonHeight)
    end
    return titleHeight+detailHeight+2+#(footer.groups or {})*(buttonHeight+gap),detailHeight,titleHeight
end

local function layoutWindow(v,x,y,w,h)
    local page=v.page
    v.x,v.y,v.w,v.h=x,y,w,h
    local large=page.large==true
    local splitPlan=page.footer and page.picker and page.picker.side=="left"
    v.large,v.rowHeight=large,large and 62 or 46
    local width=math.min((large or page.grid) and w or page.wide and 1100 or 760,math.max(1,w-(large and 12 or 20)))
    local height=math.min((large or page.grid or page.wide) and h or 595,math.max(1,h-(large and 12 or 22)))
    v.win:SetSize(width,height)
    v.pane:SetSize(width,height)
    place(v.frame,0,0,width,height)
    place(v.title,64,splitPlan and 4 or (large and 8 or 18),math.max(1,width-128),splitPlan and 30 or (large and 45 or 33))
    font(v.title,large and 32 or v.titleSize)
    if v.xButton then place(v.xButton,width-54,4,45,40) end
    v.win:SetXY(x+math.floor((w-width)/2),y+math.floor((h-height)/2))
    local left,top=16,splitPlan and 32 or math.min(large and 56 or 59, math.floor(height/6))
    local controls=page.actions or {}
    local toolbarH=splitPlan and (height<350 and 28 or 38)
        or math.max(26,math.min(large and 49 or 38, math.floor(height/8)))
    local controlFont=splitPlan and 17 or (large and 24 or nil)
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
    local body=math.max(1,width-2*left)
    local commandY=top
    local commandW=splitPlan and math.min(196,math.floor(body*0.42)) or body
    top=layoutCommands(v,left,top,commandW,toolbarH,controlFont,math.max(1,#controls))
    v.note.visible=page.notice~=nil and page.notice~=""
    if v.note.visible then
        v.note.text=page.notice
        font(v.note,splitPlan and 16 or (large and 22 or v.noteSize))
        if splitPlan and #controls>0 then
            place(v.note,left+commandW+8,commandY,math.max(1,body-commandW-8),toolbarH)
        else
            local noticeHeight=large and math.min(34,toolbarH) or toolbarH
            place(v.note,left,top,body,noticeHeight)
            top=top+noticeHeight+3
        end
    end
    local footerButtonH=splitPlan and (height>=390 and 42 or 31) or math.min(34,toolbarH)
    local footerLineH=splitPlan and height<350 and 16 or 20
    local inlineFooter=splitPlan and height<305 and body>=280 and #(page.footer.groups or {})==1
        and not page.footer.detail
    local footerH,detailH,footerTitleH=footerMetrics(page.footer,body,footerLineH,footerButtonH,height<350,inlineFooter)
    local footerTop=height-10-footerH
    local bottom=math.max(1,footerTop-top-5)
    place(v.background,left-4,top-2,body+8,bottom+4)
    local mainX=left
    if page.picker then
        local gutter=10
        local fraction=page.picker.fraction or 0.36
        local pickerW=math.max(1,math.min(large and 560 or (splitPlan and 390 or 302),math.floor(body*fraction)))
        body=math.max(1,body-pickerW-gutter)
        v.picker.large,v.picker.rowHeight=large,v.rowHeight
        v.picker.compact=splitPlan and height<350
        v.picker.inlineSearch=splitPlan and height<315
        if v.picker.compact then v.picker.rowHeight=40 end
        if page.picker.categories then
            -- Keep All, Weapons and Selected in reach even in landscape.
            v.picker.rowHeight=math.max(25,math.min(42,math.floor((bottom-2*gap)/3)))
            if bottom<96 then v.rowHeight=40 end
        end
        local pickerX=left+body+gutter
        if page.picker.side=="left" then
            pickerX,mainX=left,left+pickerW+gutter
        end
        layoutPicker(v.picker,pickerX,top,pickerW,bottom)
    end
    v.stackedActions=page.rowActionWidths~=nil and body<(page.rowActionStackWidth or 320)
    if v.stackedActions then v.rowHeight=splitPlan and height<260 and 58 or 66 end
    if page.listTitle then
        if not v.listTitle then
            v.listTitle=label("ACSScrollListTitle",18,CS.UnityEngine.Color.black)
            v.pane:AddChild(v.listTitle)
        end
        v.listTitle.text,v.listTitle.visible=page.listTitle,true
        font(v.listTitle,18,true)
        local titleHeight=splitPlan and 25 or 27
        place(v.listTitle,mainX+4,top,math.max(1,body-8),titleHeight)
        top,bottom=top+titleHeight+3,math.max(1,bottom-titleHeight-3)
    elseif v.listTitle then
        v.listTitle.visible=false
    end
    place(v.content,mainX,top,body,bottom)
    place(v.empty,mainX,top,body,math.min(bottom,v.rowHeight))
    if page.footer or v.footerButtons then
        layoutFooter(v,left,footerTop,width-2*left,footerTitleH,detailH,footerButtonH,inlineFooter)
    end
end

layoutFooter=function(v,left,top,width,lineHeight,detailHeight,buttonHeight,inline)
    local footer=not v.hideFooter and v.page.footer
    v.footerActions={}
    if not v.footerButtons and footer then
        v.footerButtons={}
        v.footerTitle=label("ACSScrollFooterTitle",18,CS.UnityEngine.Color.black)
        v.footerDetail=label("ACSScrollFooterDetail",15,CS.UnityEngine.Color.black)
        v.footerDetail.singleLine=false
        v.pane:AddChild(v.footerTitle)
        v.pane:AddChild(v.footerDetail)
    end
    if not footer then
        if not v.footerButtons then return end
        v.footerTitle.visible,v.footerDetail.visible=false,false
        if v.footerBar then v.footerBar.visible=false end
        for _,btn in ipairs(v.footerButtons) do btn.visible=false end
        return
    end
    v.footerTitle.visible,v.footerDetail.visible=not (inline and footer.input),detailHeight>0
    v.footerTitle.text,v.footerDetail.text=footer.title or "",footer.detail or ""
    local labelWidth=inline and math.min(155,math.floor(width*0.30)) or width
    local inputWidth=0
    if footer.input then
        if not v.footerBar then
            v.footerBar=make("InputTextField").asCom
            v.footerBar.name="ACSScrollFooterInput"
            v.pane:AddChild(v.footerBar)
            local dice=v.footerBar:GetChild("n2")
            if dice then dice.visible=false end
            v.footerInput=v.footerBar:GetChild("title").asTextInput
            v.footerInput.onChanged:Add(function()
                local spec=v.page.footer and v.page.footer.input
                if spec and spec.change and active(v) and not v.settingFooterInput then
                    invoke(v,spec.change,v.footerInput.text)
                end
            end)
        end
        inputWidth=inline and labelWidth or math.min(156,math.floor(width/3))
        v.settingFooterInput=true
        v.footerInput.promptText=footer.input.placeholder or ""
        if v.footerInput.text~=footer.input.text then v.footerInput.text=footer.input.text or "" end
        v.settingFooterInput=false
        v.footerBar.visible=true
        local inputX=inline and left or left+width-inputWidth
        place(v.footerBar,inputX,top,inputWidth,lineHeight)
        place(v.footerInput,7,0,math.max(1,inputWidth-14),lineHeight)
    elseif v.footerBar then
        v.footerBar.visible=false
    end
    place(v.footerTitle,left,top,math.max(1,labelWidth-(not inline and inputWidth>0 and inputWidth+8 or 0)),lineHeight)
    font(v.footerTitle,inline and 16 or 18,true)
    if detailHeight>0 then place(v.footerDetail,left,top+lineHeight,width,detailHeight) end
    local groupX=inline and left+labelWidth+gap or left
    local groupY=inline and top or top+lineHeight+detailHeight+2
    local groupWidth=inline and width-labelWidth-gap or width
    local index=0
    local groups=footer.groups or {}
    for row,group in ipairs(groups) do
        local cw=math.max(1,math.floor((groupWidth-math.max(0,#group-1)*gap)/math.max(1,#group)))
        for col,action in ipairs(group) do
            index=index+1
            v.footerActions[index]=action
            local btn=v.footerButtons[index]
            if not btn then
                btn=make("WndBnt3").asButton
                btn.name="ACSScrollFooter"..index
                v.pane:AddChild(btn)
                local i=index
                tap(v,btn,function()
                    local slot=v.footerActions[i]
                    if slot and slot.enabled~=false then invoke(v,slot.run,v.query,v.scroller.posY) end
                end)
                v.footerButtons[index]=btn
            end
            btn.title,btn.visible,btn.grayed=action.label,true,action.enabled==false
            menuButton(btn,groupX+(col-1)*(cw+gap),groupY+(row-1)*(buttonHeight+gap),cw,buttonHeight,17)
            local label=btn:GetTextField()
            if label then font(label,17,action.primary==true) end
        end
    end
    for i=index+1,#v.footerButtons do v.footerButtons[i].visible=false end
end

local function layoutDock(v,x,y,w,h)
    local page=v.page
    v.x,v.y,v.w,v.h=x,y,w,h
    local width=math.max(1,math.floor(math.min(438,w*(w<600 and .50 or .43))-8))
    local height=math.max(1,h-12)
    place(v.pane,x+w-width-6,y+6,width,height)
    place(v.frame,0,0,width,height)
    local tight,compact=height<345,height<270
    local left,header=8,compact and 27 or (tight and 32 or 36)
    local body=math.max(1,width-2*left)
    local buttonHeight=compact and 22 or (tight and 26 or 32)
    local closeWidth=math.min(30,math.floor(width/5))
    local backWidth=page.back and math.min(78,math.floor(width/3)) or 0
    v.large,v.rowHeight=false,compact and 34 or (tight and 40 or 46)
    font(v.title,width>=285 and 22 or 18)
    place(v.title,left+backWidth,2,math.max(1,body-backWidth-closeWidth),header-2)
    if v.xButton then place(v.xButton,width-closeWidth-3,2,closeWidth,header-4) end
    v.back.visible=page.back~=nil
    if page.back then menuButton(v.back,left,2,backWidth,header-4,16) end
    v.searchBar.visible,v.clear.visible=page.searchable==true,page.searchable==true
    local top=header+2
    if page.searchable then
        local clearWidth=math.min(53,math.floor(body/4))
        local inputWidth=math.max(1,body-clearWidth-5)
        place(v.searchBar,left,top,inputWidth,buttonHeight)
        place(v.search,6,0,math.max(1,inputWidth-12),buttonHeight)
        menuButton(v.clear,left+inputWidth+5,top,clearWidth,buttonHeight,15)
        top=top+buttonHeight+5
    end
    local columns=width<255 and 2 or 4
    if tight then columns=4 end
    top=layoutCommands(v,left,top,body,buttonHeight,width<255 and 16 or 17,columns)
    local lineHeight=compact and 14 or (tight and 16 or 20)
    local footerHeight,detailHeight,footerTitleHeight=footerMetrics(page.footer,body,lineHeight,buttonHeight,compact)
    local noticeHeight=(page.footer or (page.notice and page.notice~="")) and lineHeight or 0
    local footerTop=height-7-footerHeight-noticeHeight
    -- On short screens give the category list its own search and the
    -- entire dock body. Keep the underlying item, query and quantity.
    v.hideFooter=page.picker and footerTop-top-5 < 65+2*v.rowHeight
    if v.hideFooter then
        v.searchBar.visible,v.clear.visible=false,false
        for _,button in ipairs(v.commands) do button.visible=false end
        top,footerTop=header+2,height-6
        footerHeight,noticeHeight=0,0
    elseif footerTop-top-5<v.rowHeight then
        footerTop=footerTop+detailHeight
        footerHeight,detailHeight=footerHeight-detailHeight,0
        if footerTop-top-5<v.rowHeight and noticeHeight>0 then
            footerTop,noticeHeight=footerTop+noticeHeight,0
        end
    end
    local bottom=math.max(1,footerTop-top-5)
    place(v.background,left-3,top-2,body+6,bottom+4)
    place(v.content,left,top,body,bottom)
    place(v.empty,left,top,body,math.min(bottom,v.rowHeight))
    v.content.visible=not page.picker
    if page.picker then
        v.picker.large,v.picker.rowHeight=false,v.rowHeight
        layoutPicker(v.picker,left,top,body,bottom)
    end
    layoutFooter(v,left,footerTop,body,footerTitleHeight,detailHeight,buttonHeight)
    v.note.visible=noticeHeight>0 and page.notice~=nil and page.notice~=""
    if v.note.visible then
        v.note.text=page.notice
        font(v.note,16)
        place(v.note,left,footerTop+footerHeight,body,lineHeight)
    end
end

local function layout(v,x,y,w,h)
    if v.dock then layoutDock(v,x,y,w,h) else layoutWindow(v,x,y,w,h) end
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
    local pane=make("WindowSelectCommon").asCom
    v.pane=pane
    if v.dock then
        pane.name,pane.opaque="ACSScrollDock",true
    else
        v.win=gui.Window()
        v.win.contentPane=pane
        v.win.modal=true
    end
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
    if not v.dock and GameMain.ACSTrackWindow then
        GameMain.ACSTrackWindow(v.win,function() close(v) end)
    end
end

function menu:Show(owner,page)
    assert(owner and page and page.rows and (page.choose or page.rowActions),"缺少滚动菜单内容")
    local v=current
    if v and (v.owner~=owner or not showing(v) or v.dock~=(page.dock==true)
        or (v.page.rowActions==true)~=(page.rowActions==true) or v.page.rowActionSlots~=page.rowActionSlots) then close(v);v=nil end
    local ok,err=pcall(function()
        if not v then
            v={owner=owner,dock=page.dock==true,slots={},commands={},paths={},generation=0}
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
        if not showing(v) then
            if v.dock then CS.FairyGUI.GRoot.inst:AddChild(v.pane) else v.win:Show() end
        end
        filter(v,page.offset,page.focusId)
        if page.picker then filter(v.picker,page.picker.offset) end
        if page.pause==false and v.clock then
            local clock=v.clock
            v.clock=nil
            clock:Play(0,true)
        elseif not v.dock and page.pause~=false and not v.clock then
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
    if not active(v) or disposed(v) then close(v);return end
    if not showing(v) then requestClose(v);return end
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
