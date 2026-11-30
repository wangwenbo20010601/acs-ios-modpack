# 修仙模拟器 · iOS 门派工具与养成

这个仓库为《了不起的修仙模拟器》国际移动版提供一个可直接导入的门派工具和养成模组。它按一份 84 项 PC 启用清单整理，23 项主包内置、5 项主包依赖、1 项可选手机版、28 项独立适配包、1 项手机原生、26 项尚未适配。 [查看逐项对照](COMPATIBILITY.md)

## 在 iPhone 上导入

1. 打开《了不起的修仙模拟器》国际版的模组商店，点右上角 **GitHub**。
2. 粘贴仓库首页地址：https://github.com/wangwenbo20010601/acs-ios-modpack
3. 下载并启用「修仙模拟器 · iOS 门派工具与养成」。进入模组列表确认快捷键连接器及下列依赖已启用。若客户端提示缺少依赖，可在同一入口逐个粘贴它们的仓库首页。
4. 先载入测试存档。进入地图后看 FPS 数字，点选建筑找到「风水详情」，再打开快捷键连接器点「1 倍」和「5 倍」。这三步分别检查了脚本加载、触屏入口和依赖注册。存档中还没建小乾坤界时，可以先测前两项功能。

游戏工作室将 GitHub 导入入口设在模组商店右上角。如果手机上看不到这个入口，先核对游戏发行版本。[游戏工作室的移动版安装示例](https://github.com/GSQStudio/acs1_example_mod#readme)

### 预设依赖

- [快捷键连接器](https://github.com/Jai-ACS/Mod-HotkeyAdapter)
- [显示格子更多的信息](https://github.com/Jai-ACS/Mod-ShowMoreGridInfo)
- [极乐世界20251005](https://github.com/Jai-ACS/Mod-Elysium)
- [修炼辅助——显示交易价格](https://github.com/Jai-ACS/Mod-ShowSectPrices)
- [显示功法匹配度](https://github.com/ilhamfadheel/ShowLawStatsV2)
- [加速版迷雾全开](https://github.com/satosiki108/acs_open_all_fog)

## 安装后可以试什么

| 功能 | 游戏内入口与效果 |
| --- | --- |
| 调速与显示 | 从快捷键连接器点暂停、1、5、10、20、40 或 60 倍，回到 1 倍恢复正常。画面文字显示平均渲染帧率。 |
| 风水与搬物 | 点建筑查看风水。点地面物品可移动或拆分一个，再选空地。小乾坤界或门户运转后，可以点「自动收纳」。 |
| 门派经营 | 六个代理区域提高仓储上限，藏经阁扩容。新安排的行商每 10–15 天到访，新生成的普通行商携带 2–5 万灵石。 |
| 修炼与历练 | 配置涉及宗门贸易、蒲团与法座聚灵、淬体、合格目标搜魂以及前古至宝事件。每项的数值与生效条件见清单。 |

整合包同时启用内置功能。希望只改一种玩法时，可使用该项的独立 Git 包。已有极乐世界时，独立版修炼辅助与法宝归阵应分别测试，避免两个模组同时执行同一动作。原版异界裂缝的日期限制已从移动版移除。

「极乐世界」还提供带「灵」标签伤势的自动治疗。仅需自动修炼、自动治疗或法宝归阵时，可先用它的设置，省去安装对应独立包的步骤。[移动版功能说明](https://github.com/Jai-ACS/Mod-Elysium/blob/1.1/README-zh.md)

## 电脑端重建可选项

- 独立适配的设置、脚本、蓝图及 UI 原素材保存在制作者的原模组或本地 Git 包。公开仓库提供转换补丁，需使用对应版本的 PC 原件重建。GitHub 导入根仓库时只会加载主包及其依赖。
- 标为「重建补丁」的条目使用 Python 3.9+。命令是 `python tools/rebuild.py 工坊数字ID "workshop/content/955900" "新输出目录"`。程序逐个校验源文件及重建结果，封面统一使用此仓库的方形图。
- 标为「重建规则」的数据包需要 Python 3、Pillow、lxml 和工作室的移动 Settings。命令是 `python tools/data/apply_local_data_patch.py --game "游戏目录" --workshop "workshop/content/955900" --mobile-settings "解压的Settings" --out "新输出目录" --ids 工坊数字ID`。[工作室配置文件](https://github.com/GSQStudio/acs1_mods/tree/master/Docs)
- 单独发布重建包时，让输出包的 `Info.json` 和 `Preview.png` 位于其 GitHub 仓库根目录，建立数字版本 Release，再在手机粘贴该仓库首页。只把它放在另一个仓库的子目录不能提供独立的游戏导入地址。

## 验证范围

已检查包的目录、脚本语法、配置记录和 Git 版本。触屏脚本的部分行为另用模拟游戏对象验证。iPhone 真机的 UI、加载顺序、存档与帧率表现需要在设备上验收。

工坊来源逐项链接在清单中，手机版依赖保留各维护者的发布地址。[官方移动模组目录](https://github.com/GSQStudio/acs1_mods)
