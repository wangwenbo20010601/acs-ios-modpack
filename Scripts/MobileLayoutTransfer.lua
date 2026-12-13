local transfer = GameMain:GetMod("ACSLayoutTransfer")
local order = {"Terrain","Buildings","Plants","Items","Zones"}
local names = {Terrain="地形",Buildings="建筑",Plants="植物",Items="物资",Zones="区域"}
local prefix = "ACSL3/"
local sources = setmetatable({}, {__mode="k"})
local busy = false

-- Byte lengths allow arbitrary Unicode, line breaks and delimiters in every
-- layer. No code or metatables are reconstructed when this record is read.
function transfer:Encode(parts)
    local out={tostring(#parts),"\n"}
    for i=1,#parts do
        local part=parts[i]
        assert(type(part)=="string","快照字段不是字符串")
        out[#out+1]=#part.."\n"
        out[#out+1]=part
    end
    return table.concat(out)
end
local function lengthAt(data,pos)
    local endAt=data:find("\n",pos,true)
    assert(endAt and endAt-pos<=15,"快照长度字段不完整")
    local text=data:sub(pos,endAt-1)
    assert(text:match("^%d+$") and (#text==1 or text:sub(1,1)~="0"),"快照长度字段错误")
    return tonumber(text),endAt+1
end
function transfer:Decode(data)
    assert(type(data)=="string","快照已损坏")
    local count,pos=lengthAt(data,1)
    assert(count<=math.floor((#data-pos+1)/2),"快照字段数无效")
    local parts={}
    for i=1,count do
        local size
        size,pos=lengthAt(data,pos)
        assert(size<=#data-pos+1,"快照字段被截断")
        parts[i]=data:sub(pos,pos+size-1)
        pos=pos+size
    end
    assert(pos==#data+1,"快照含有多余字节")
    return parts
end

local function check(data)
    -- Adler-32, reducing in bounded blocks to stay exact on Lua doubles.
    local a,b=1,0
    for first=1,#data,4096 do
        for i=first,math.min(first+4095,#data) do
            a=a+data:byte(i)
            b=b+a
        end
        a,b=a%65521,b%65521
    end
    return ("%d/%08x"):format(#data,b*65536+a)
end

local function file(slot)
    assert(slot=="A" or slot=="B","地图预约槽位无效")
    local folder=CS.UnityEngine.Application.persistentDataPath
    assert(type(folder)=="string" and folder~="","游戏数据目录不可用")
    return CS.System.IO.Path.Combine(folder,"ACSCommunityIOS-MapLayout-"..slot..".dat")
end

function transfer:IsLayout(marker)
    return type(marker)=="string" and marker:sub(1,#prefix)==prefix
end
local function read(marker)
    assert(transfer:IsLayout(marker),"没有可用的地图快照")
    local slot,size,checksum,pos=marker:match("^ACSL3/([ABP])/(%d+)/(%x%x%x%x%x%x%x%x)()")
    assert(slot and #size<=15,"地图预约标记无效")
    local data
    if slot=="P" then
        assert(marker:sub(pos,pos)=="\n","内嵌地图快照已损坏")
        data=marker:sub(pos+1)
    else
        assert(pos==#marker+1,"地图预约标记含有无效内容")
        data=CS.System.IO.File.ReadAllText(file(slot))
    end
    assert(type(data)=="string" and #data==tonumber(size) and check(data)==size.."/"..checksum,"地图快照校验失败，请从原档重新预约")
    local parts=transfer:Decode(data)
    assert(#parts>=#order+1 and #parts<=#order+3 and parts[1]~="","地图快照缺少配置或图层")
    return parts
end

local function active(map)
    assert(map and CS.XiaWorld.World.Instance.map==map,"当前地图已切换")
end
local function layers()
    local all={}
    for _,key in ipairs(order) do
        local layer=GameMain:GetMod("ACSLayout"..key,true)
        assert(layer and layer.Capture and layer.Plan and layer.Apply and layer.Verify,
            "缺少同图新开组件："..names[key])
        all[key]=layer
    end
    assert(all.Zones.Clear and all.Items.Clear and all.Buildings.RestoreMoves and all.Plants.Blocks,
        "同图新开组件版本不一致，请完整更新模组")
    return all
end
local function guarded(fn)
    assert(not busy,"正有另一次地图快照操作在执行")
    busy=true
    local ok,result,detail=pcall(fn)
    busy=false
    if not ok then error(result,0) end
    return result,detail
end
local function step(label,f,...)
    local ok,result,why=pcall(f,...)
    if not ok or result==false then
        local message=tostring(ok and (why or "未完成") or result)
        local native=message:match("[\r\n]%s*at%s+([%w_.+]+)")
        if native then
            print("同图新开 "..label.."："..message)
            message=message:match("^[^\r\n]+").."（"..native.."）"
        end
        error(label.."："..message,0)
    end
    return result
end
-- RemoteStorage keeps virtual stacks outside the tile and building indexes.
-- CanUse depends on working buildings, not on whether the stock exists.
local function stockCount(q)
    if type(q)~="number" then q=Lib.ToNumber(q) end
    assert(q and q>=0 and q<=2147483647 and q==math.floor(q),"小乾坤界数量无效")
    return q
end
local function readStock(map)
    local ring=map.SpaceRing
    if not ring then return end
    assert(ring.ForeachItemInStorage and ring.GetItemCount,
        "当前版本无法读取小乾坤界清单，请检查游戏和模组版本")
    local stock,seen={},{}
    ring:ForeachItemInStorage(function(id,q)
        assert(type(id)=="string" and id~="" and not seen[id],"小乾坤界物品编号无效或重复")
        seen[id]=true
        q=stockCount(q)
        if q>0 then stock[id]=q end
    end)
    for id,q in pairs(stock) do
        assert(stockCount(ring:GetItemCount(id))==q,"小乾坤界数量变动："..id)
    end
    return stock
end
local function encodeStock(stock)
    local ids,parts={},{"ACSR1"}
    for id in pairs(stock) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do
        parts[#parts+1]=id
        parts[#parts+1]=("%d"):format(stock[id])
    end
    return transfer:Encode(parts)
end
local function planStock(payload)
    local parts=transfer:Decode(payload)
    assert(parts[1]=="ACSR1" and #parts%2==1,"小乾坤界清单格式损坏")
    local stock,e={},CS.XiaWorld
    for i=2,#parts,2 do
        local id,raw=parts[i],parts[i+1]
        assert(id~="" and not stock[id] and raw:match("^[1-9]%d*$"),"小乾坤界物品或数量损坏")
        local count=stockCount(tonumber(raw))
        local def=e.ThingMgr.Instance:GetDef(e.g_emThingType.Item,id,true)
        assert(def and def.Name==id,"缺少小乾坤界物品定义："..id)
        stock[id]=count
    end
    return stock
end
local function applyStock(map,target)
    local before=assert(readStock(map),"无法访问小乾坤界")
    local ring=map.SpaceRing
    local function adjust(id,want)
        local delta=want-stockCount(ring:GetItemCount(id))
        if delta~=0 then ring:AddStorage(id,delta,false) end
        assert(stockCount(ring:GetItemCount(id))==want,"小乾坤界写入数量不符："..id)
    end
    for id in pairs(before) do if not target[id] then adjust(id,0) end end
    for id,want in pairs(target) do adjust(id,want) end
end
local function verifyStock(map,target)
    local actual=assert(readStock(map),"无法复核小乾坤界")
    for id,q in pairs(target) do
        assert(actual[id]==q,"小乾坤界 "..id.." 应有 "..q.."，实有 "..(actual[id] or 0))
    end
    for id in pairs(actual) do assert(target[id],"小乾坤界多出 "..id) end
end
local function inventory(buildings,items,stock)
    local hosts={}
    for _,row in ipairs(buildings.rows) do
        local cell=hosts[row.key] or {}
        hosts[row.key]=cell
        cell[row.name]=(cell[row.name] or 0)+1
    end
    local ground,stored=0,0
    for _,row in ipairs(items.rows) do
        if row.owner=="" then ground=ground+1 else
            local cell=hosts[row.key]
            assert(cell and cell[row.owner]==1,"物品缺少唯一的原建筑 "..row.owner.."（格 "..row.key.."），请回原档重新预约")
            stored=stored+1
        end
    end
    local count=#buildings.rows
    local extra=""
    if stock then
        local kinds,units=0,0
        for _,n in pairs(stock) do kinds,units=kinds+1,units+n end
        extra=("小乾坤界 %d 种，共 %d 件。"):format(kinds,units)
    end
    return ("ACSC1/%d/%d/%d"):format(count,ground,stored),
        ("建筑 %d 座，地面物品 %d 堆，建筑容器内 %d 堆。"):format(count,ground,stored)..extra
end

function transfer:Save(map,header,oldMarker)
    return guarded(function()
        active(map)
        assert(type(header)=="string" and header~="","缺少开局配置")
        local all=layers()
        local parts,view={header},{map=map,plans={}}
        for _,key in ipairs(order) do
            active(map)
            local layer=all[key]
            local snapshot=step("读取"..names[key],layer.Capture,layer,map,view)
            assert(type(snapshot)=="string","没有读到"..names[key])
            view.plans[key]=assert(step("检查"..names[key],layer.Plan,layer,map,snapshot,view))
            parts[#parts+1]=snapshot
        end
        local stock=step("读取小乾坤界",readStock,map)
        local counts,detail=inventory(view.plans.Buildings,view.plans.Items,stock)
        view=nil
        parts[#parts+1]=counts
        if stock then
            local payload=encodeStock(stock)
            step("检查小乾坤界",planStock,payload)
            parts[#parts+1]=payload
        end
        local data=self:Encode(parts)
        local stamp=check(data)
        local slot=type(oldMarker)=="string" and oldMarker:match("^ACSL3/A/") and "B" or "A"
        -- Only the inactive slot is written. The caller publishes the new
        -- marker in a separate preference after this exact read-back.
        local stored=pcall(function()
            local path=file(slot)
            local io=CS.System.IO.File
            io.WriteAllText(path,data)
            assert(io.ReadAllText(path)==data,"写入地图快照失败")
        end)
        sources[map]=true
        if stored then return prefix..slot.."/"..stamp,detail end
        return prefix.."P/"..stamp.."\n"..data,detail
    end)
end
function transfer:Header(marker) return read(marker)[1] end

local function run(map,plans,all,actions)
    local function call(name,fn,...)
        if actions then
            local ok,err=pcall(function(...) active(map);step(name,fn,...) end,...)
            if not ok then actions[#actions+1]=tostring(err) end
        else
            active(map)
            step(name,fn,...)
        end
    end
    call("清理新局区域",all.Zones.Clear,all.Zones,map)
    call("清理新局物资",all.Items.Clear,all.Items,map)
    local function blocked(key) return all.Plants:Blocks(plans.Plants,key) end
    for _,key in ipairs(order) do
        if key=="Buildings" then call("还原建筑",all.Buildings.Apply,all.Buildings,map,plans.Buildings,blocked)
        else call("还原"..names[key],all[key].Apply,all[key],map,plans[key]) end
    end
    if plans.Stock then call("还原小乾坤界",applyStock,map,plans.Stock) end
    local view={map=map}
    for _,key in ipairs(order) do
        call("复核"..names[key],function()
            local verified,reason=all[key]:Verify(map,plans[key],view)
            return verified==true,reason
        end)
    end
    if plans.Stock then call("复核小乾坤界",verifyStock,map,plans.Stock) end
end

function transfer:Restore(map,marker,expectedHeader,progress)
    return guarded(function()
        active(map)
        assert(not sources[map],"请从主菜单创建新游戏，不能覆盖原地图")
        if progress then progress("1/3  核对预约文件") end
        local parts=read(marker)
        if expectedHeader then assert(parts[1]==expectedHeader,"地图快照与预约不符") end
        if progress then progress("2/3  备份新地图并检查物资") end
        local all=layers()
        local desired,backup={},{}
        local view={map=map,plans=backup}
        for i,key in ipairs(order) do
            active(map)
            local layer=all[key]
            local old=step("备份新局"..names[key],layer.Capture,layer,map,view)
            desired[key]=assert(step("检查原档"..names[key],layer.Plan,layer,map,parts[i+1],view))
            backup[key]=assert(step("检查新局备份"..names[key],layer.Plan,layer,map,old,view))
            assert(step("复核新局备份"..names[key],layer.Verify,layer,map,backup[key],view)==true,
                "新局"..names[key].."无法完整备份")
        end
        view=nil
        local remote=parts[#order+3]
        local stock=remote and step("检查原档小乾坤界",planStock,remote)
        local previous=step("备份新局小乾坤界",readStock,map)
        local hint="新局无法写入小乾坤界。请在原档暂停自动收纳，将库存取到地面后重新预约。"
        if previous then
            assert(map.SpaceRing.AddStorage or (not (stock and next(stock)) and not next(previous)),hint)
            backup.Stock=step("检查新局小乾坤界",planStock,encodeStock(previous))
            -- A legacy five-layer snapshot says nothing about remote stock.
            -- Preserve anything the new game supplied instead of erasing it.
            desired.Stock=stock or backup.Stock
        else assert(not (stock and next(stock)),hint) end
        inventory(backup.Buildings,backup.Items)
        local counts,detail=inventory(desired.Buildings,desired.Items,stock)
        if previous and not remote then
            detail=detail.."本次预约未包含小乾坤界，已保留新局界内库存。如需带入原库存，请回原档重新预约。"
        end
        local recorded=parts[#order+2]
        if recorded then
            assert(counts==recorded,"原档建筑或物资清单与快照不符，请从原档重新预约")
        elseif #desired.Buildings.rows==0 and #desired.Items.rows==0 and #desired.Zones.rows>0 then
            error("旧版预约留有区域，但建筑和物资清单均为空。请回到有建筑和物资的原存档，重新预约「复用当前布局和物资」。",0)
        end
        -- Keep mutation, verification and any rollback in one uninterrupted
        -- call. Never expose a half-written map to another frame.
        if progress then progress("3/3  还原并复核布局、作物与库存") end
        active(map)
        local ok,reason=pcall(run,map,desired,all)
        if not ok then
            if CS.XiaWorld.World.Instance.map~=map then
                error(tostring(reason).."。执行期间游戏切换了地图，请退出本次新局。",0)
            end
            local failed={}
            run(map,backup,all,failed)
            -- Undo any relocation during rollback before restoring the original
            -- destinations recorded during the failed forward operation.
            for _,set in ipairs({backup,desired}) do
                local moved,err=pcall(step,"还原新局人物位置",all.Buildings.RestoreMoves,all.Buildings,map,set.Buildings)
                if not moved then failed[#failed+1]=tostring(err) end
            end
            if #failed>0 then
                error(tostring(reason).."。新局回滚未完全通过，请退出本次新局且不要保存。\n"..table.concat(failed,"\n"),0)
            end
            error(tostring(reason).."。已还原本次新局的地图和人物位置。",0)
        end
        return true,detail
    end)
end
