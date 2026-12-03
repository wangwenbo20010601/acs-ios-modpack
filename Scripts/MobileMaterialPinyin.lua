-- Generated from mobile item and formula names. Word overrides handle contextual readings.
local mod = GameMain:GetMod("ACSMaterialPinyin")
local groups = {
    a="奥螯",
    b="不丙便八兵冰包北半吧宝崩币布悲捕斑本板榜白百碑碧脖蔽薄补豹贝败避饼鳊",
    c="初刺参尘尺常才承春材残沉测炽疮础磁纯苁苍草菜藏虫蚕蚩赐赤车锤陈齿",
    d="丁东丹代兜典冬刀地大定帝当德打斗殿毒沌淡滴点的短胆荡蛋达道钉铛锭锻雕靛鲷鲽鼎",
    e="二儿恶",
    f="伐凤分发封峰拂放斧方法浮福符粉粪缝腐蜚赋风飞饭",
    g="傀光公冠刚功古圭工干庚弓归怪搞攻果根癸竿给罡膏菇观谷轨镐阁骨高鲑龟",
    h="会凰函化华厚后含喙回坏好寒寰慧护毁毫汇河浣海混湟火灰狐环画秽糊红花葫虎虹衡货赫还骸魂鹤黄黑",
    j="九佳僵具军击剑剪加劫卷圾坚基家寂尖尽局巨己建技接旧晶机极洁灸烬玑甲界祭竭筋简籍精纪结绝聚脚菊蛟角记迹金集颈饺鲫鳉鸡",
    k="块坤壳孔开枯矿科空",
    l="乐儡六凉利力卵垃录戮拉料李来梨棱流灵炼烈狼率琅理离笼箓类粮罗芦莲落蓝裂轮铃陋雷露骆鲤鳞鹿龙",
    m="卖名命喵密明木梅棉模母毛灭猛猫磨秘美脉莽萌蘑蛮貊门面魔鳗麋麦",
    n="内农凝囊宁年廿念泥牛纳逆",
    o="藕",
    p="仆佩帕披拍拼普炮牌牝珀瓶皮盘破脯蒲袍谱辟",
    q="七乾其千启奇契情旗权枪棋气泉泣清漆炁犬琴祈秋窃窍群裙请雀青鳅鳍",
    r="人壬容日染燃纫肉蓉韧",
    s="三上世丝书伞伤兽刹十卅双四圣塑失始宿尸山师手摄散时杀松枢树梭死氏水沙深煞狮生盛矢石砂神笋素缩舍色蛇蜀衫衰裳识试诗豕身锁闪食髓鳝",
    t="体偷兔同吞图土塔天太头庭替桃桐痛瞳童脱藤贪途通铁铜驼骰",
    w="万丸乌五亡吻外戊无未梧武污物王纹腕苇蚊蛙闻",
    x="下仙休信修先凶匣吸墟夏小希形心息新星杏泻涎熊玄璇箱续羲虚虾蟹血行象辛邪闲陷雪霄霞须馐香鲜",
    y="一义乙云仪佑元印原壹夜妖宇岩幽异引影御忆愿摇月杨永液源演炎烟焰焱牙玉琊用盈硬羽耀肴芽英荧药衍衣逸遗邀野银阳阴陨雨音颜饮鱼鸭",
    z="专之仗再制周咒壮子字宙尊州座总战执掌斩智朱柱棕植止烛爪猪珍珠皂真知砖砸祖种竹筑籽紫纸终脂芝诛诸赭踵转造遮重针镇镯长阵雉鳟",
}
local words = {
    ["人参"]="rs",
    ["赤参"]="cs",
    ["参芝九窍丸"]="szjqw",
}
local characters = {}
local utfChar = "[%z\1-\127\194-\244][\128-\191]*"
for initial, group in pairs(groups) do
    for ch in group:gmatch(utfChar) do characters[ch] = initial end
end
function mod:Initials(name)
    if type(name) ~= "string" then return "" end
    if words[name] then return words[name] end
    local result = {}
    for ch in name:gmatch(utfChar) do
        local letter = characters[ch] or (ch:match("^[A-Za-z0-9]$") and ch:lower())
        if letter then result[#result+1] = letter end
    end
    return table.concat(result)
end
