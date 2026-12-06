"""Format the installed Sunflower Handbook for the game's native two-level help index."""
from pathlib import Path
import re
from urllib.parse import quote

from lxml import etree as E

ROOT_IDS = {"XC1", "XC2", "XC3", "XC5"}
TEMPLATES = {"更多帮助1", "更多帮助2"}
MOBILE_NOTE = "葵花手册收录 7 栏、81 篇，含 51 篇工坊原文、26 篇 Wiki 导航速查和 4 篇灵宠专栏。"
COLOR = re.compile(r"\[color=#[\da-fA-F]{6}\]|\[/color\]")
SOURCE = (
    '原版 · <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=1887170498">画面好难看《葵花手册》</a>\n'
    '更新 · <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=2546598335">林夜无霜（Sarinee）《葵花手册更新》1.7</a>'
)

SUPPLEMENTAL_GUIDES = (
    (
        "CoreFormation",
        "结丹攻略 · 冲一品金丹",
        """[color=#30745b]先做什么[/color]
按「灵气上限 → 突破地块 → 天时 → 人物临门状态」准备。提前选想用的法座格打开突破预览，按面板上偏低的项目补，等到临开丹时再复核一遍。

[color=#30745b]一、提高弟子的灵气上限[/color]
先补功法要求里不足的基础属性，再学提高气感或灵气最大值的秘籍。可以在藏经阁用「灵气上限」筛选，例如九州大法。地母灵液、赤参、紫芝也值得提前备好；用药前查看弟子的药效状态、承受能力与道具说明。装备和符箓提前穿好，开丹前回满自己的灵气。想继续抬上限，可以通过修炼消耗精元来炼精化气。

[color=#30745b]二、同一个法座要看三个指标[/color]
房间风水先做到大吉，然后看法座所在的那一格，从地表、地板和附近材料补地块五行。优先选生助本功法的地块，金功法用土，水用金，木用水，火用木，土用火。最后单独查法座格的灵气读数，聚灵物放在能覆盖法座的距离，分批布置后回看读数和五行。看到更高的地块灵气时，也顺手确认五行匹配没有掉下来。

[color=#30745b]三、先选日子，再调天气[/color]
火优先春，土优先夏，水优先秋，木优先冬，可先看相应季节第 10 日。金可先看季末第 24 日。火、木优先白天，金、水优先夜间，土与无属性可以先试薄暮或拂晓。想加天气时，逐项看「天气」与「阴阳」两栏，因为天气会改变自然光照。开丹时间长时，可以从有利时段偏早的时间开始。武当玄天真武两仪妙道的阴丹和阳丹分别按水与火的需求查看。

[color=#30745b]四、最后一遍预览[/color]
切到调心，等心境稳定并留出余量。可用清心丹、清心草或心境符箓，再看情绪和伤病。确认功法匹配无明显短板，修炼进度满足突破要求。临开丹依次核对人物灵气回满、风水和五行合适、落脚格灵气浓、时节天气有利、心境显示正常。比较两个方案时，每次只换一个条件，容易找出目前最值得补的项目。

[color=#30745b]进阶速查[/color]
二品约 8.5 万、一品约 14.5 万、超品约 30 万金丹灵气，可作预览参考。丹药和秘籍提升人物上限，聚灵阵提升落脚格的浓度。两项可以一起提高，品级以当前游戏预览和最终结果为准。

资料 · <a href="https://wiki.biligame.com/acs/%E7%BB%93%E4%B8%B9">了不起的修仙模拟器 Wiki《结丹》</a>、游戏内「内门修炼」帮助。""",
    ),
    (
        "SpiritPetTraining",
        "灵宠培养 · 灵性与煞性路线",
        """[color=#30745b]在游戏里怎么选[/color]
点本门灵宠，打开右侧「灵宠培养」。偏灵适合辅助和防御，偏煞适合战斗输出。可选关掉自动培养，按方向推荐锻炼，沿用原版倾向，或指定护体、御丹、灵气、灵智、术法其中一项。按方向推荐时，偏灵优先护体，偏煞优先御丹。自动模式用原版行为反馈，食谱、进食反馈和喂药继续由玩家管理。

[color=#30745b]怎样影响行为[/color]
鼓励让该行为更容易被选中，反对会降低频率，降到最低档时可能不再自行执行。偏灵可先鼓励整理物品、采矿、伐木、浇灌和陪玩。偏煞可先关注攻击敌人和屠宰。偏煞自动反馈会跳过鼓励攻击同门、宾客、凡人、建筑和衣物，也跳过鼓励乱排泄或给弟子喂通泄散。这些行为仍可由玩家在原版反馈里手动选择。

[color=#30745b]灵宠平时会做什么[/color]
进食可按食物单独训练，也可在饮食面板设优先类别。进食累计后会排泄，可训练去指定点。攻击既能手动指挥，也能按训练自行行动，有些术法会自动放。娱乐低时会玩玩具或陪弟子玩，精力低时可能回巢睡觉或与弟子同睡。灵智提高后可帮外门做工、帮内门修行，或把指定的昏迷人物与遗体搬到设定地点。娱乐充足时才尝试锻炼，食谱会影响所得的属性成长。

下一篇「哪些行为改灵煞」可查具体方向。""",
    ),
)

SPIRIT_PET_SECTION = ("SpiritPets", "灵宠专栏", (
    ("SpiritPetFood", "灵宠食谱 · 喂食和用药", """[color=#30745b]想练哪项，就选相应食物[/color]
佳果 → 灵智。梨 7，龙涎果 12。
熟食 → 护体。家常菜 10，佳肴 12，珍馐美食 15。
香蕈 → 灵气。香菇 3，芝草（灵芝）5。
地鲜 → 术法。莲藕 6，人参 9。
肉类 → 御丹。例如猪肉 4、鸡蛋 5、鱼肉 10。
以上是对应食物在原版食谱里的营养值，锻炼时才用到这些数值。

[color=#30745b]药物和食谱怎么看[/color]
药物有各自效果，服后有三天吸收时间，其间追加其他药物不会生效。常规营养会提高相应锻炼的成长效果，也有食物会改变肥胖度或强壮度。以当前灵宠的食谱与营养分类为准；同类食物可以优先选择自己能稳定供应的品种。幼年期先照顾需求，到成长期再按目标安排食谱。"""),
    ("SpiritPetAttributes", "灵宠属性 · 成长、肥胖与强壮", """[color=#30745b]成长阶段[/color]
成长度随时间增加。低于 30% 是幼年，尚不能通过食谱获得成长效果；30% 起进入成长期，适合安排训练；达到 100% 后成年。成长阶段会改变需求和可用能力。

[color=#30745b]五项属性[/color]
灵智影响训练速度，也关系到行为与神通解锁。灵气决定能量上限，影响持续施法和内丹供能。护体提高灵气护盾的承伤能力。术法影响伤害和消耗，御丹影响内丹的攻击属性。

[color=#30745b]灵煞与体形[/color]
灵煞来自行为习惯，偏灵时防御见长，偏煞时更擅长攻击，达到阶段后外观也可能变化。肥胖度与强壮度会随进食和行为变化。偏瘦时跑动和术法冷却占优，偏胖会有较高灵气，但移动较慢。体形偏纤细利于术法，偏强壮利于御丹。挑食物时可同时看营养和体形，按想练的路线搭配。"""),
    ("SpiritPetTraining", "灵宠培养 · 灵性与煞性路线", None),
    ("SpiritPetJustice", "灵宠行为速查 · 哪些行为改灵煞", """[color=#30745b]鼓励后倾向灵性[/color]
浇灌、整理物品、采矿、伐木、陪玩。
在排泄点排泄、照顾和治疗弟子、把昏迷外门送回床等也偏灵。

[color=#30745b]鼓励后倾向煞性[/color]
吃粪便（原版行为名为「吃屎」）、喂通泄散、屠宰。
攻击外门、攻击内门、攻击建筑、攻击衣服、攻击陌生凡人、攻击敌人。
在田里排泄、在植物旁排泄、在床上排泄、在巢旁排泄、在仓库排泄。想培养灵性，可以在原版反馈中反对这些行为。门派内优先训练对敌行为。

[color=#30745b]通常不直接改变灵煞[/color]
玩玩具（原版也叫「玩东西」）、搜刮物品、训练灵气、训练御丹、训练护体、训练灵智、训练术法，以及「对友术法」「对敌术法」等独立项目。部分把昏迷人物送到指定地点的行为也记为 0。可根据需要训练这些项目。

[color=#30745b]档位怎么理解[/color]
游戏按训练后的行为等级 L1 到 L5 合计贡献。上面偏灵行为的典型分值依次是 −1、+1、+1、+2、+3，偏煞行为通常为 +1、−1、−1、−2、−3。同种行为反对到最低档的贡献可能反向，所以要结合面板读数与实际需要选择。"""),
))

WIKI_SECTIONS = (
    ("WikiBasics", "游戏基础简介", (
        ("BasicOverview", "基本概述", "基本概述",
         "开局先暂停，确认食物、水源、木料和可用弟子，再划仓库、农田并安排住处。屏幕底部用于发布收获、砍伐、开采、狩猎等任务。点顶部弟子可看状态与当前任务，右下角倍率和暂停键控制时间。左下「目标」可按名称查找人物和物品。"),
        ("CharacterPanel", "角色面板", "角色面板",
         "点弟子姓名或肖像打开详情。看基础属性判断功法匹配，看技能分配外门工作，看需求和情绪决定要不要暂停修炼或出行。受伤时检查具体部位和病因，再选择治疗。人物特质、经历和佩戴物可以从各自的详情查看实际加成。"),
        ("OuterWork", "外门工作", "外门工作",
         "在「工作」安排弟子的作息和工作优先级。先保证做饭、搬运等刚需有人做，再按技能安排建造、耕种、医护。任务堆着时依次检查工种、工作时间、路径、材料和目标是否被禁用。地图命令创建的是任务，要等合适的弟子接手。"),
        ("Rooms", "建筑与房间", "建筑与房间",
         "先拉墙和门围出连续空间，再选床、炉或书架等功能建筑。选材料前同时看五行和温度，建后检查门是否通行、房间是否闭合和功能建筑是否可用。仓库、农田和药田从「建造」里的区域工具划选。"),
        ("FengShui", "五行风水", "五行风水",
         "建观星台后可看地格五行与建筑风水。先点床、炉等功能建筑检查吉凶，再用地板、墙或摆设补周边元素。相生顺序为木、火、土、金、水、再回到木。建筑本身的风水与弟子突破地格的五行匹配都值得单独查看。"),
        ("Practice", "内门修炼", "内门修炼",
         "先用五维和功法属性选择主修，再安排符合五行的修炼位置。修炼目标可切换平衡、修行、调心与练功。修炼用精元提升灵气上限，练习和研习各有用途。到瓶颈时看详情中的具体要求，再挑时、挑地突破。"),
        ("SectCombat", "门派征伐", "门派征伐",
         "战斗前确认出战弟子的灵气、法宝和术法，安排外围弟子远离战区。门派关系、山门防御、阵法和世界据点可以分别管理。准备阵法时先检查阵眼、成员与位置，接战后再根据消耗调整。"),
        ("TradeExpansion", "交易与扩张", "交易与扩张",
         "行商看交易区和实际库存，门派交易从天下选择目标；拍卖先核对灵石和最高愿付价格。扩张从「势力」看代理点的特产、人口和事件，派人前先确认预计收益及需要投入的资源。"),
        ("DivinePractice", "神道修行", "神道修行",
         "先从历练、信徒或代理点积累信仰，再用于恢复、神国建设或回应愿望。神道心境会分阶段要求不同的心绪、人性和神性。卡关时先看该阶段的条件，再在平衡、克己和纵欲之间选择，也可用心斋处理心绪。"),
        ("Jianghu", "异闻与江湖", "异闻与江湖",
         "建立门派后，从「异闻」查看人物、隐秘和线索。外出前先看相关人的所在地、门派关系和结识渠道；交谈时可以从同一线索多找一个人求证。搜集到的线索常用于解锁主线及门派事件。"),
        ("SpiritPetOverview", "灵宠养成", "灵宠养成",
         "经原版流程获得灵宠后，可教它助人、战斗、搬运与锻炼。到「灵宠专栏」可以逐项查看食谱、成长属性、偏灵偏煞的培养路线和行为速查。主包的自动培养入口位于灵宠被选中时的右侧工具栏。"),
        ("AnimalTransformation", "动物化形", "动物化形",
         "妖兽启智后会出现灵智、思绪和化形进度。先检查影响它的环境与思绪，再安排思考并准备渡过化形劫。遇到已有倒计时的妖族弟子，可在详情核对期限、灵气与恢复能力。"),
        ("BodyPractice", "炼体修行", "炼体修行",
         "体修通过吐纳或吞噬收集精华，用来淬炼部位、组合词条和练成秘体。想要特定精华时，可先根据时段、天气和地格安排吐纳。现有秘体看清部位、条目要求和激活条件再重练。"),
        ("Awakening", "万物通灵", "万物通灵",
         "选择可通灵的物品，先查其基础品阶、五行和通灵条件。已有精怪可从人物详情看天赋和修炼需求。为培养路线选材料时，同时核对对应类型与五行带来的差异，并保留原料用于其他生产。"),
        ("OtherSystems", "其他系统", "其他系统",
         "这里可查话外别传、藏经阁、建筑蓝图、消息管理、门规和灵契等专题。想传承功法时先核实有没有建成可用的藏经阁；复用建筑布局可从对应的蓝图与建造入口查找。"),
        ("Navigation", "玩法导航", "玩法导航",
         "刚开局可从「基本概述 → 外门工作 → 建筑与房间 → 五行风水」顺着看。门派稳定后，再读内门修炼、交易与扩张。培养神修、体修、妖族或灵宠时，从各自篇目进入；开始为结丹、渡劫做准备时，切到「游戏进阶资料」。"),
    )),
    ("WikiAdvanced", "游戏进阶资料", (
        ("Glossary", "名词释义", "名词释义",
         "灵气上限指弟子能容纳多少灵气，地块灵气是当前位置的浓度，聚灵可以改变邻近格的浓度。精元用于炼精化气；参悟用于研习秘籍；道行会影响后续研习花费。门派声望、交情、角色机缘和天谴各有不同面板。"),
        ("Secrets", "秘闻资料", "秘闻资料",
         "把秘闻分为剧情、周期活动、拍卖、随机事件与古书线索来查。先核对触发条件、地点、剩余时间和适合的人选，再派弟子出门。回顾太一石匣、昆仑法会、异界来客等条目时，可按事件全名在手册搜索。"),
        ("Adventure", "历练资料", "历练资料",
         "选定目标后再配人。历练地点的常规产出和特殊机遇是两回事，想找道具先查地点条目与触发条件。看清弟子的机缘、五维和当前状态，再从「天下」或主包「历练管理」安排出发；可配合「全地点产出」交叉看。"),
        ("Rumors", "异闻资料", "异闻资料",
         "按人物、门派或线索名称查异闻。查看人物相识情况和事件前后顺序，再用游戏中的「异闻」回看自己已掌握的线索。若同名地点同时出现在秘闻与历练资料中，先根据当前任务目标确认入口。"),
        ("CoreFormation", "结丹", None, None),
        ("Tribulation", "渡劫详解", "天劫",
         "开劫前先分辨化形、瓶颈、道行、寿元、滞留或飞升等类型，确认倒计时、天劫五行和强度。按实际情况准备法宝、护体、灵气回复和场地五行。功德、天谴、难度及重复渡劫次数都会影响部分劫的强度。"),
        ("SoulDivision", "元神寄托", "分神",
         "从原版「元神分神」查看当前弟子有多少可用分神、本次寄托的条件和预览效果。先确定目标属性，再选择适合的寄托物并核对所需的品质或能力。道行、寿元或滞留天劫也可能提供额外的元神。"),
        ("Insight", "参悟获取", "参悟获取",
         "先在秘籍详情核对研习消耗和道行变化，列出目标秘籍。再从日常修炼、历练、参悟道具和原生录入等途径补充；计划录入时先选对领悟的弟子。优先学习主修和突破需要的秘籍，留够后续消耗。"),
        ("Laws", "功法资料", "功法资料",
         "选功法时一起核对五行、五维、境界瓶颈和可学神通。把人物当前属性与功法面板对照，再考虑是否适合结丹、炼宝、炼丹等用途。原版藏经阁可看门派收藏；主包的「灵气上限」筛选可找提高最大灵气的秘籍。"),
        ("Reincarnates", "特殊轮回者", "特殊轮回者",
         "开局可在当前人选的「轮回者」里按姓名查找。挑人时先定职责，再比五维、年龄、种族、特质和经历。Wiki 名录中的人物资料可作选人参考，具体属性以当前存档中的人物面板为准。"),
    )),
)


def mobile_lines(text):
    """Keep the guide's wording and carry an open color over a line boundary."""
    colors, result = [], []
    for raw in text.splitlines():
        line = re.sub(r"[\t\u3000 ]+", " ", raw.strip())
        parts, start = list(colors), 0
        for tag in COLOR.finditer(line):
            parts.append(line[start:tag.start()])
            if tag.group() == "[/color]":
                if colors:  # The Workshop text contains one unmatched closing tag.
                    colors.pop()
                    parts.append(tag.group())
            else:
                colors.append(tag.group())
                parts.append(tag.group())
            start = tag.end()
        parts.extend([line[start:], "[/color]" * len(colors)])
        rendered = "".join(parts)
        if COLOR.sub("", rendered).strip():
            result.append(rendered)
        elif result and result[-1]:
            result.append("")
    return result


def add_entry(section, key, title, body, root=None):
    attrs = {"Name": key}
    if root:
        attrs["Root"] = root
    entry = E.SubElement(section, "Help", attrs)
    E.SubElement(entry, "Title").text = title
    E.SubElement(entry, "Text").text = E.CDATA(body)


def add_wiki_sections(index):
    expanded = {key: (title, body) for key, title, body in SUPPLEMENTAL_GUIDES}
    home = "https://wiki.biligame.com/acs/"
    for key, title, articles in WIKI_SECTIONS:
        group = "ACSSunflower_" + key
        titles = "\n".join(expanded[article][0] if article in expanded else label
                           for article, label, _, _ in articles)
        intro = (f"选择篇目看游戏内速查，每篇末尾保留 Wiki 原条目入口。\n\n{titles}\n\n"
                 f'资料 · <a href="{home + quote("首页")}">了不起的修仙模拟器 Wiki 首页</a>')
        add_entry(index, group, "葵花手册 · " + title, intro)
        for article, label, wiki_page, summary in articles:
            if wiki_page is None:
                label, body = expanded[article]
            else:
                source_url = home + quote(wiki_page)
                body = f'{summary}\n\n资料 · <a href="{source_url}">了不起的修仙模拟器 Wiki《{wiki_page}》</a>'
            add_entry(index, "ACSSunflower_" + article, label, body, group)


def add_spirit_pet_section(index):
    key, title, articles = SPIRIT_PET_SECTION
    group = "ACSSunflower_" + key
    source = ('资料 · 玩家提供的灵宠知识截图、游戏原版灵宠行为和食谱数据、'
              '<a href="https://wiki.biligame.com/acs/%E7%81%B5%E5%AE%A0%E5%85%BB%E6%88%90">Wiki《灵宠养成》</a>。')
    titles = "\n".join(label for _, label, _ in articles)
    add_entry(index, group, "葵花手册 · " + title, "点篇名查看对应内容。\n\n" + titles + "\n\n" + source)
    training = next(body for name, _, body in SUPPLEMENTAL_GUIDES if name == "SpiritPetTraining")
    for article, label, body in articles:
        add_entry(index, "ACSSunflower_" + article, label, (body or training) + "\n\n" + source, group)


def render_reader_catalog(xml_bytes):
    """Make the direct reader and native help use the same IDs, order and text."""
    def literal(text):
        if text is None:
            return "false"
        level = "="
        while "]" + level + "]" in text:
            level += "="
        return "[" + level + "[" + text + "]" + level + "]"

    result = ['-- Generated from ACSSunflower.xml by format_sunflower_help.py.',
              'local book = GameMain:GetMod("ACSSunflowerPages")', 'book.entries = {']
    for node in E.fromstring(xml_bytes).findall("./List/Help"):
        fields = (node.get("Name"), node.get("Root"), node.findtext("Title"), node.findtext("Text"))
        result.append("    {" + ", ".join(map(literal, fields)) + "},")
    result.append("}")
    return ("\n".join(result) + "\n").encode("utf-8")


def format_help(source):
    docs = E.parse(str(source)).findall("./List/Help")
    roots = [node for node in docs if not node.get("Root")]
    if {node.get("Name") for node in roots} != ROOT_IDS:
        raise ValueError("Unexpected Workshop help categories")
    bad = [node.get("Name") for node in docs if node.get("Root") and node.get("Root") not in ROOT_IDS]
    if set(bad) - TEMPLATES:
        raise ValueError(f"Unexpected orphan help topics: {bad}")

    xml = E.Element("Helps")
    index = E.SubElement(xml, "List")
    for category in roots:
        original_key = category.get("Name")
        group_key = "ACSSunflower_" + original_key
        children = [node for node in docs if node.get("Root") == original_key]
        title = category.findtext("Title")
        contents = "\n".join(node.findtext("Title") for node in children)
        intro = f"点「{title}」下的篇名，可在右侧上下滑动查看全文。\n\n{contents}\n\n{SOURCE}"
        add_entry(index, group_key, "葵花手册 · " + title, intro)
        for child in children:
            body = "\n".join(mobile_lines(child.findtext("Text"))).strip()
            key = "ACSSunflower_" + child.get("Name")
            add_entry(index, key, child.findtext("Title"), body, group_key)
    add_wiki_sections(index)
    add_spirit_pet_section(index)
    return E.tostring(xml, encoding="UTF-8", xml_declaration=True, pretty_print=True)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_bytes(format_help(args.source))
