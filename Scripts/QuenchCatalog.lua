-- Planning data derived from GSQStudio/acs1_mods, Docs/Settings.rar.
-- The game decides the actual roll, level, slot availability and mutually exclusive groups.
local catalog = GameMain:GetMod("ACSQuenchCatalog")

local labels = {
    ["QuenchingLabel_Lv0_Base"] = {id="QuenchingLabel_Lv0_Base", name="壳词条", max=999, rate=1, group=""},
    ["QuenchingLabel_Lv0_Base_Bone"] = {id="QuenchingLabel_Lv0_Base_Bone", name="百炼骨骼", max=999, rate=1, group=""},
    ["QuenchingLabel_Lv0_Base_Flesh"] = {id="QuenchingLabel_Lv0_Base_Flesh", name="百炼血肉", max=999, rate=1, group=""},
    ["QuenchingLabel_Lv0_Base_Organ"] = {id="QuenchingLabel_Lv0_Base_Organ", name="百炼脏腑", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Brain"] = {id="QuenchingLabel_Lv0_Brain", name="百炼之脑", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Ear"] = {id="QuenchingLabel_Lv0_Ear", name="百炼之耳", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Eye"] = {id="QuenchingLabel_Lv0_Eye", name="百炼之眼", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Genitals"] = {id="QuenchingLabel_Lv0_Genitals", name="百炼之器", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Heart"] = {id="QuenchingLabel_Lv0_Heart", name="百炼之心", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Intestines"] = {id="QuenchingLabel_Lv0_Intestines", name="百炼之肠", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Kidney"] = {id="QuenchingLabel_Lv0_Kidney", name="百炼之肾", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Liver"] = {id="QuenchingLabel_Lv0_Liver", name="百炼之肝", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Lung"] = {id="QuenchingLabel_Lv0_Lung", name="百炼之肺", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Mouth"] = {id="QuenchingLabel_Lv0_Mouth", name="百炼之口", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Nose"] = {id="QuenchingLabel_Lv0_Nose", name="百炼之鼻", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Spine"] = {id="QuenchingLabel_Lv0_Spine", name="百炼之脊", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Spleen"] = {id="QuenchingLabel_Lv0_Spleen", name="百炼之脾", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Stomach"] = {id="QuenchingLabel_Lv0_Stomach", name="百炼之胃", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv0_Throat"] = {id="QuenchingLabel_Lv0_Throat", name="百炼之喉", max=100, rate=1, group=""},
    ["QuenchingLabel_Lv1_A01_Huo"] = {id="QuenchingLabel_Lv1_A01_Huo", name="火灵化", max=16, rate=5, group="WuXing"},
    ["QuenchingLabel_Lv1_A01_Jin"] = {id="QuenchingLabel_Lv1_A01_Jin", name="金灵化", max=16, rate=5, group="WuXing"},
    ["QuenchingLabel_Lv1_A01_Mu"] = {id="QuenchingLabel_Lv1_A01_Mu", name="木灵化", max=16, rate=5, group="WuXing"},
    ["QuenchingLabel_Lv1_A01_Shui"] = {id="QuenchingLabel_Lv1_A01_Shui", name="水灵化", max=16, rate=5, group="WuXing"},
    ["QuenchingLabel_Lv1_A01_Tu"] = {id="QuenchingLabel_Lv1_A01_Tu", name="土灵化", max=16, rate=5, group="WuXing"},
    ["QuenchingLabel_Lv1_B01_All"] = {id="QuenchingLabel_Lv1_B01_All", name="锐化骨骼", max=16, rate=5, group=""},
    ["QuenchingLabel_Lv1_B02_All"] = {id="QuenchingLabel_Lv1_B02_All", name="钢化骨骼", max=16, rate=5, group=""},
    ["QuenchingLabel_Lv1_F01_All"] = {id="QuenchingLabel_Lv1_F01_All", name="灵化血肉", max=16, rate=5, group=""},
    ["QuenchingLabel_Lv1_O01_All"] = {id="QuenchingLabel_Lv1_O01_All", name="机能活化", max=16, rate=5, group=""},
    ["QuenchingLabel_Lv2_B01_All"] = {id="QuenchingLabel_Lv2_B01_All", name="玄煞之骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_Chun"] = {id="QuenchingLabel_Lv2_B01_Chun", name="复原之骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_DaYaoYuanJing"] = {id="QuenchingLabel_Lv2_B01_DaYaoYuanJing", name="妖蚀骸骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_Dong"] = {id="QuenchingLabel_Lv2_B01_Dong", name="封绝之骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_Qiu"] = {id="QuenchingLabel_Lv2_B01_Qiu", name="极尽之骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_SiHunZhiXi"] = {id="QuenchingLabel_Lv2_B01_SiHunZhiXi", name="灰化骨骼", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_WuHuiJingHua"] = {id="QuenchingLabel_Lv2_B01_WuHuiJingHua", name="邪生骨纹", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B01_Xia"] = {id="QuenchingLabel_Lv2_B01_Xia", name="激生之骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_B02_DaYaoYuanJing"] = {id="QuenchingLabel_Lv2_B02_DaYaoYuanJing", name="狂气之骨", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_All"] = {id="QuenchingLabel_Lv2_F01_All", name="血肉增生", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_Chun"] = {id="QuenchingLabel_Lv2_F01_Chun", name="再生之血", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_DaYaoYuanJing"] = {id="QuenchingLabel_Lv2_F01_DaYaoYuanJing", name="妖蚀血肉", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_Dong"] = {id="QuenchingLabel_Lv2_F01_Dong", name="沉眠之血", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_Qiu"] = {id="QuenchingLabel_Lv2_F01_Qiu", name="凋零之血", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_SiHunZhiXi"] = {id="QuenchingLabel_Lv2_F01_SiHunZhiXi", name="灭活血肉", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_WuHuiJingHua"] = {id="QuenchingLabel_Lv2_F01_WuHuiJingHua", name="突触增变", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F01_Xia"] = {id="QuenchingLabel_Lv2_F01_Xia", name="激涌之血", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F02_All"] = {id="QuenchingLabel_Lv2_F02_All", name="侵蚀之血", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_F02_DaYaoYuanJing"] = {id="QuenchingLabel_Lv2_F02_DaYaoYuanJing", name="狂气之血", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_All"] = {id="QuenchingLabel_Lv2_O01_All", name="无生之息", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_Chun"] = {id="QuenchingLabel_Lv2_O01_Chun", name="机能复新", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_DaYaoYuanJing"] = {id="QuenchingLabel_Lv2_O01_DaYaoYuanJing", name="妖蚀脏器", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_Dong"] = {id="QuenchingLabel_Lv2_O01_Dong", name="机能归藏", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_Qiu"] = {id="QuenchingLabel_Lv2_O01_Qiu", name="机能圆熟", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_SiHunZhiXi"] = {id="QuenchingLabel_Lv2_O01_SiHunZhiXi", name="腐生脏器", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_WuHuiJingHua"] = {id="QuenchingLabel_Lv2_O01_WuHuiJingHua", name="内体激变", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O01_Xia"] = {id="QuenchingLabel_Lv2_O01_Xia", name="机能激化", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv2_O02_DaYaoYuanJing"] = {id="QuenchingLabel_Lv2_O02_DaYaoYuanJing", name="狂气化生", max=9, rate=7, group=""},
    ["QuenchingLabel_Lv3_B01_All"] = {id="QuenchingLabel_Lv3_B01_All", name="通灵玉骨", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_EXHuo"] = {id="QuenchingLabel_Lv3_B01_EXHuo", name="地火千炼之骨", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_B01_EXJin"] = {id="QuenchingLabel_Lv3_B01_EXJin", name="天金刃化之骨", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_B01_EXMu"] = {id="QuenchingLabel_Lv3_B01_EXMu", name="生玄木化之骨", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_B01_EXShui"] = {id="QuenchingLabel_Lv3_B01_EXShui", name="通形彻鸣之髓", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_B01_EXTu"] = {id="QuenchingLabel_Lv3_B01_EXTu", name="岩化万钧之骨", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_B01_GuShouGuFen"] = {id="QuenchingLabel_Lv3_B01_GuShouGuFen", name="蛮化骨骼", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_JiaoLongYuanJing"] = {id="QuenchingLabel_Lv3_B01_JiaoLongYuanJing", name="龙纹角骨", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_SiHunZhiXi"] = {id="QuenchingLabel_Lv3_B01_SiHunZhiXi", name="空髓骨", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_TaiYangJingHua"] = {id="QuenchingLabel_Lv3_B01_TaiYangJingHua", name="燃炽之骸", max=4, rate=9, group="RiYue"},
    ["QuenchingLabel_Lv3_B01_TaiYinJingHua"] = {id="QuenchingLabel_Lv3_B01_TaiYinJingHua", name="寒彻之骨", max=4, rate=9, group="RiYue"},
    ["QuenchingLabel_Lv3_B01_WuHuiJingHua"] = {id="QuenchingLabel_Lv3_B01_WuHuiJingHua", name="吞灵之骨", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_WuXingZhiJing"] = {id="QuenchingLabel_Lv3_B01_WuXingZhiJing", name="幻形之骨", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_XiongFengYuanJing"] = {id="QuenchingLabel_Lv3_B01_XiongFengYuanJing", name="空坚凤髓", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_YongJiJingSui"] = {id="QuenchingLabel_Lv3_B01_YongJiJingSui", name="斥异之骸", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B01_ZhuLongYuanJing"] = {id="QuenchingLabel_Lv3_B01_ZhuLongYuanJing", name="恶狱之骸", max=4, rate=9, group="YinYang"},
    ["QuenchingLabel_Lv3_B02_WuHuiJingHua"] = {id="QuenchingLabel_Lv3_B02_WuHuiJingHua", name="外殖畸生", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_B02_ZhuLongYuanJing"] = {id="QuenchingLabel_Lv3_B02_ZhuLongYuanJing", name="善庭之骨", max=4, rate=9, group="YinYang"},
    ["QuenchingLabel_Lv3_F01_All"] = {id="QuenchingLabel_Lv3_F01_All", name="活化血肉", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_EXHuo"] = {id="QuenchingLabel_Lv3_F01_EXHuo", name="煌尽炽燃之血", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_F01_EXJin"] = {id="QuenchingLabel_Lv3_F01_EXJin", name="五灵通雷之肌", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_F01_EXMu"] = {id="QuenchingLabel_Lv3_F01_EXMu", name="重明蔓生之肌", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_F01_EXShui"] = {id="QuenchingLabel_Lv3_F01_EXShui", name="万流汇灵之血", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_F01_EXTu"] = {id="QuenchingLabel_Lv3_F01_EXTu", name="聚生沙化血肉", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_F01_GuShouJingXue"] = {id="QuenchingLabel_Lv3_F01_GuShouJingXue", name="失控血肉", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_JiaoLongYuanJing"] = {id="QuenchingLabel_Lv3_F01_JiaoLongYuanJing", name="龙鳞化", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_SiHunZhiXi"] = {id="QuenchingLabel_Lv3_F01_SiHunZhiXi", name="渴血之肌", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_TaiYangJingHua"] = {id="QuenchingLabel_Lv3_F01_TaiYangJingHua", name="日辉之血", max=4, rate=9, group="RiYue"},
    ["QuenchingLabel_Lv3_F01_TaiYinJingHua"] = {id="QuenchingLabel_Lv3_F01_TaiYinJingHua", name="月华之肌", max=4, rate=9, group="RiYue"},
    ["QuenchingLabel_Lv3_F01_WuHuiJingHua"] = {id="QuenchingLabel_Lv3_F01_WuHuiJingHua", name="寄生肉瞳", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_WuXingZhiJing"] = {id="QuenchingLabel_Lv3_F01_WuXingZhiJing", name="虚化血肉", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_XiongFengYuanJing"] = {id="QuenchingLabel_Lv3_F01_XiongFengYuanJing", name="嗜火之血", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_YongJiJingSui"] = {id="QuenchingLabel_Lv3_F01_YongJiJingSui", name="斥异血肉", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F01_ZhuLongYuanJing"] = {id="QuenchingLabel_Lv3_F01_ZhuLongYuanJing", name="幽影之血", max=4, rate=9, group="YinYang"},
    ["QuenchingLabel_Lv3_F02_SiHunZhiXi"] = {id="QuenchingLabel_Lv3_F02_SiHunZhiXi", name="无感之肌", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_F02_ZhuLongYuanJing"] = {id="QuenchingLabel_Lv3_F02_ZhuLongYuanJing", name="明光之肌", max=4, rate=9, group="YinYang"},
    ["QuenchingLabel_Lv3_O01_All"] = {id="QuenchingLabel_Lv3_O01_All", name="绝境潜能", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_EXHuo"] = {id="QuenchingLabel_Lv3_O01_EXHuo", name="丙丁火极化相", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_O01_EXJin"] = {id="QuenchingLabel_Lv3_O01_EXJin", name="庚辛金极化相", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_O01_EXMu"] = {id="QuenchingLabel_Lv3_O01_EXMu", name="甲乙木极化相", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_O01_EXShui"] = {id="QuenchingLabel_Lv3_O01_EXShui", name="壬癸水极化相", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_O01_EXTu"] = {id="QuenchingLabel_Lv3_O01_EXTu", name="戊己土极化相", max=4, rate=9, group="EXWuXing"},
    ["QuenchingLabel_Lv3_O01_JiaoLongYuanJing"] = {id="QuenchingLabel_Lv3_O01_JiaoLongYuanJing", name="雷御之息", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_SiHunZhiXi"] = {id="QuenchingLabel_Lv3_O01_SiHunZhiXi", name="潜默冥息", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_TaiYangJingHua"] = {id="QuenchingLabel_Lv3_O01_TaiYangJingHua", name="太阳之息", max=4, rate=9, group="RiYue"},
    ["QuenchingLabel_Lv3_O01_TaiYinJingHua"] = {id="QuenchingLabel_Lv3_O01_TaiYinJingHua", name="太阴之息", max=4, rate=9, group="RiYue"},
    ["QuenchingLabel_Lv3_O01_WuHuiJingHua"] = {id="QuenchingLabel_Lv3_O01_WuHuiJingHua", name="脏器裂殖", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_WuXingZhiJing"] = {id="QuenchingLabel_Lv3_O01_WuXingZhiJing", name="空化之力", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_XiongFengYuanJing"] = {id="QuenchingLabel_Lv3_O01_XiongFengYuanJing", name="火御之息", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_YongJiJingSui"] = {id="QuenchingLabel_Lv3_O01_YongJiJingSui", name="斥异之力", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O01_ZhuLongYuanJing"] = {id="QuenchingLabel_Lv3_O01_ZhuLongYuanJing", name="幽明轮转", max=4, rate=9, group="YinYang"},
    ["QuenchingLabel_Lv3_O02_All"] = {id="QuenchingLabel_Lv3_O02_All", name="先天返照", max=4, rate=9, group=""},
    ["QuenchingLabel_Lv3_O02_ZhuLongYuanJing"] = {id="QuenchingLabel_Lv3_O02_ZhuLongYuanJing", name="善恶兼形", max=4, rate=9, group="YinYang"},
    ["QuenchingLabel_Lv4_A01_JieMieJingHua"] = {id="QuenchingLabel_Lv4_A01_JieMieJingHua", name="破灭之力", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A01_TaiXuJingHua"] = {id="QuenchingLabel_Lv4_A01_TaiXuJingHua", name="太虚神元", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A01_XuanTianZiQi"] = {id="QuenchingLabel_Lv4_A01_XuanTianZiQi", name="周天星辉", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A02_JieMieJingHua"] = {id="QuenchingLabel_Lv4_A02_JieMieJingHua", name="道化之力", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A02_TaiXuJingHua"] = {id="QuenchingLabel_Lv4_A02_TaiXuJingHua", name="八极真力", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A02_XuanTianZiQi"] = {id="QuenchingLabel_Lv4_A02_XuanTianZiQi", name="三垣尊力", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A03_JieMieJingHua"] = {id="QuenchingLabel_Lv4_A03_JieMieJingHua", name="天地之光尘", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A03_TaiXuJingHua"] = {id="QuenchingLabel_Lv4_A03_TaiXuJingHua", name="五行万化", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_A03_XuanTianZiQi"] = {id="QuenchingLabel_Lv4_A03_XuanTianZiQi", name="五德辟劫", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_B01_All"] = {id="QuenchingLabel_Lv4_B01_All", name="原祖化", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_B01_JiuYangZhenHua"] = {id="QuenchingLabel_Lv4_B01_JiuYangZhenHua", name="九煌炎骸", max=1, rate=12, group="EXRiYue"},
    ["QuenchingLabel_Lv4_B01_XuanYueZhenJing"] = {id="QuenchingLabel_Lv4_B01_XuanYueZhenJing", name="灵明玉骨", max=1, rate=12, group="EXRiYue"},
    ["QuenchingLabel_Lv4_F01_All"] = {id="QuenchingLabel_Lv4_F01_All", name="原祖化", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_F01_JiuYangZhenHua"] = {id="QuenchingLabel_Lv4_F01_JiuYangZhenHua", name="三阳赤血", max=1, rate=12, group="EXRiYue"},
    ["QuenchingLabel_Lv4_F01_XuanYueZhenJing"] = {id="QuenchingLabel_Lv4_F01_XuanYueZhenJing", name="太素冰肌", max=1, rate=12, group="EXRiYue"},
    ["QuenchingLabel_Lv4_O01_All"] = {id="QuenchingLabel_Lv4_O01_All", name="原祖化", max=1, rate=12, group=""},
    ["QuenchingLabel_Lv4_O01_JiuYangZhenHua"] = {id="QuenchingLabel_Lv4_O01_JiuYangZhenHua", name="洪炉外演", max=1, rate=12, group="EXRiYue"},
    ["QuenchingLabel_Lv4_O01_XuanYueZhenJing"] = {id="QuenchingLabel_Lv4_O01_XuanYueZhenJing", name="玄窍内生", max=1, rate=12, group="EXRiYue"},
    ["QuenchingLabel_Special1"] = {id="QuenchingLabel_Special1", name="九烈之脊", max=1, rate=12, group=""},
    ["QuenchingLabel_Special2"] = {id="QuenchingLabel_Special2", name="太虚之脑", max=1, rate=12, group=""},
    ["QuenchingLabel_Special3"] = {id="QuenchingLabel_Special3", name="超越之心", max=1, rate=12, group=""},
}

local bodyParts = {
    ["AbdominalShell"] = {"Bone", "BaseCache"},
    ["BackShell"] = {"Bone", "BaseCache"},
    ["Beak"] = {"Bone", "BaseCache"},
    ["Belly"] = {"Flesh", "BaseCache"},
    ["BigCanineTooth"] = {"Bone", "BaseCache"},
    ["Body"] = {"Organ", "BaseCache"},
    ["BodyFeather"] = {"Flesh", "BaseCache"},
    ["BodyFlesh"] = {"Flesh", "BaseCache"},
    ["BodyFur"] = {"Flesh", "BaseCache"},
    ["BodyScale"] = {"Flesh", "BaseCache"},
    ["Brain"] = {"Organ", "BaseCache_Brain"},
    ["Bristles"] = {"Flesh", "BaseCache"},
    ["Chest"] = {"Flesh", "BaseCache"},
    ["Cockscomb"] = {"Flesh", "BaseCache"},
    ["Dorsum"] = {"Flesh", "BaseCache"},
    ["DownCanineTooth"] = {"Bone", "BaseCache"},
    ["Face"] = {"Flesh", "BaseCache"},
    ["Genitals"] = {"Organ", "BaseCache_Genitals"},
    ["Head"] = {"Organ", "BaseCache"},
    ["HeadFeather"] = {"Flesh", "BaseCache"},
    ["HeadFlesh"] = {"Flesh", "BaseCache"},
    ["HeadFur"] = {"Flesh", "BaseCache"},
    ["Heart"] = {"Organ", "BaseCache_Heart"},
    ["Hips"] = {"Flesh", "BaseCache"},
    ["Intestines"] = {"Organ", "BaseCache_Intestines"},
    ["Kidney"] = {"Organ", "BaseCache_Kidney"},
    ["LeftArmFeather"] = {"Flesh", "BaseCache"},
    ["LeftArmFur"] = {"Flesh", "BaseCache"},
    ["LeftBClawBone"] = {"Bone", "BaseCache"},
    ["LeftBClawFlesh"] = {"Flesh", "BaseCache"},
    ["LeftBHoof"] = {"Bone", "BaseCache"},
    ["LeftBWeb"] = {"Flesh", "BaseCache"},
    ["LeftCrus"] = {"Flesh", "BaseCache"},
    ["LeftEar"] = {"Organ", "BaseCache_Ear"},
    ["LeftEye"] = {"Organ", "BaseCache_Eye"},
    ["LeftFClawBone"] = {"Bone", "BaseCache"},
    ["LeftFClawFlesh"] = {"Flesh", "BaseCache"},
    ["LeftFHoof"] = {"Bone", "BaseCache"},
    ["LeftFWeb"] = {"Flesh", "BaseCache"},
    ["LeftFoot"] = {"Flesh", "BaseCache"},
    ["LeftForeFinger"] = {"Bone", "BaseCache"},
    ["LeftForearm"] = {"Flesh", "BaseCache"},
    ["LeftHand"] = {"Flesh", "BaseCache"},
    ["LeftHorn"] = {"Bone", "BaseCache"},
    ["LeftHumerus"] = {"Bone", "BaseCache"},
    ["LeftLegFur"] = {"Flesh", "BaseCache"},
    ["LeftLittleFinger"] = {"Bone", "BaseCache"},
    ["LeftMetacarpal"] = {"Bone", "BaseCache"},
    ["LeftMetatarsus"] = {"Bone", "BaseCache"},
    ["LeftMiddleFinger"] = {"Bone", "BaseCache"},
    ["LeftPostbrachium"] = {"Flesh", "BaseCache"},
    ["LeftRadiusAndUlna"] = {"Bone", "BaseCache"},
    ["LeftRibs1"] = {"Bone", "BaseCache"},
    ["LeftRingFinger"] = {"Bone", "BaseCache"},
    ["LeftScapula"] = {"Bone", "BaseCache"},
    ["LeftShoulder"] = {"Flesh", "BaseCache"},
    ["LeftThigh"] = {"Flesh", "BaseCache"},
    ["LeftThighbone"] = {"Bone", "BaseCache"},
    ["LeftThumb"] = {"Bone", "BaseCache"},
    ["LeftTibia"] = {"Bone", "BaseCache"},
    ["Liver"] = {"Organ", "BaseCache_Liver"},
    ["Loin"] = {"Flesh", "BaseCache"},
    ["LongTail"] = {"Bone", "BaseCache"},
    ["LongTongue"] = {"Organ", "BaseCache"},
    ["Lung"] = {"Organ", "BaseCache_Lung"},
    ["Mouth"] = {"Organ", "BaseCache_Mouth"},
    ["Nose"] = {"Organ", "BaseCache_Nose"},
    ["Pelvis"] = {"Bone", "BaseCache"},
    ["RightArmFeather"] = {"Flesh", "BaseCache"},
    ["RightArmFur"] = {"Flesh", "BaseCache"},
    ["RightBClawBone"] = {"Bone", "BaseCache"},
    ["RightBClawFlesh"] = {"Flesh", "BaseCache"},
    ["RightBHoof"] = {"Bone", "BaseCache"},
    ["RightBWeb"] = {"Flesh", "BaseCache"},
    ["RightCrus"] = {"Flesh", "BaseCache"},
    ["RightEar"] = {"Organ", "BaseCache_Ear"},
    ["RightEye"] = {"Organ", "BaseCache_Eye"},
    ["RightFClawBone"] = {"Bone", "BaseCache"},
    ["RightFClawFlesh"] = {"Flesh", "BaseCache"},
    ["RightFHoof"] = {"Bone", "BaseCache"},
    ["RightFWeb"] = {"Flesh", "BaseCache"},
    ["RightFoot"] = {"Flesh", "BaseCache"},
    ["RightForeFinger"] = {"Bone", "BaseCache"},
    ["RightForearm"] = {"Flesh", "BaseCache"},
    ["RightHand"] = {"Flesh", "BaseCache"},
    ["RightHorn"] = {"Bone", "BaseCache"},
    ["RightHumerus"] = {"Bone", "BaseCache"},
    ["RightLegFur"] = {"Flesh", "BaseCache"},
    ["RightLittleFinger"] = {"Bone", "BaseCache"},
    ["RightMetacarpal"] = {"Bone", "BaseCache"},
    ["RightMetatarsus"] = {"Bone", "BaseCache"},
    ["RightMiddleFinger"] = {"Bone", "BaseCache"},
    ["RightPostbrachium"] = {"Flesh", "BaseCache"},
    ["RightRadiusAndUlna"] = {"Bone", "BaseCache"},
    ["RightRibs1"] = {"Bone", "BaseCache"},
    ["RightRingFinger"] = {"Bone", "BaseCache"},
    ["RightScapula"] = {"Bone", "BaseCache"},
    ["RightShoulder"] = {"Flesh", "BaseCache"},
    ["RightThigh"] = {"Flesh", "BaseCache"},
    ["RightThighbone"] = {"Bone", "BaseCache"},
    ["RightThumb"] = {"Bone", "BaseCache"},
    ["RightTibia"] = {"Bone", "BaseCache"},
    ["SamllRibs"] = {"Bone", "BaseCache"},
    ["ShortTail"] = {"Bone", "BaseCache"},
    ["SingingBag"] = {"Organ", "BaseCache"},
    ["Skull"] = {"Bone", "BaseCache"},
    ["Spine"] = {"Bone", "BaseCache_Spine"},
    ["Spleen"] = {"Organ", "BaseCache_Spleen"},
    ["Stomach"] = {"Organ", "BaseCache_Stomach"},
    ["Stomach1"] = {"Organ", "BaseCache_Stomach"},
    ["Stomach2"] = {"Organ", "BaseCache_Stomach"},
    ["Stomach3"] = {"Organ", "BaseCache_Stomach"},
    ["TailFeather1"] = {"Flesh", "BaseCache"},
    ["TailFeather2"] = {"Flesh", "BaseCache"},
    ["TailFeather3"] = {"Flesh", "BaseCache"},
    ["TailFeather4"] = {"Flesh", "BaseCache"},
    ["TailFeather5"] = {"Flesh", "BaseCache"},
    ["Throat"] = {"Organ", "BaseCache_Throat"},
    ["UpCanineTooth"] = {"Bone", "BaseCache"},
}

local baseLabels = {
    ["BaseCache"] = {["Organ"]="QuenchingLabel_Lv0_Base_Organ", ["Bone"]="QuenchingLabel_Lv0_Base_Bone", ["Flesh"]="QuenchingLabel_Lv0_Base_Flesh"},
    ["BaseCache_Brain"] = {["Any"]="QuenchingLabel_Lv0_Brain"},
    ["BaseCache_Ear"] = {["Any"]="QuenchingLabel_Lv0_Ear"},
    ["BaseCache_Eye"] = {["Any"]="QuenchingLabel_Lv0_Eye"},
    ["BaseCache_Genitals"] = {["Any"]="QuenchingLabel_Lv0_Genitals"},
    ["BaseCache_Heart"] = {["Any"]="QuenchingLabel_Lv0_Heart"},
    ["BaseCache_Intestines"] = {["Any"]="QuenchingLabel_Lv0_Intestines"},
    ["BaseCache_Kidney"] = {["Any"]="QuenchingLabel_Lv0_Kidney"},
    ["BaseCache_Liver"] = {["Any"]="QuenchingLabel_Lv0_Liver"},
    ["BaseCache_Lung"] = {["Any"]="QuenchingLabel_Lv0_Lung"},
    ["BaseCache_Mouth"] = {["Any"]="QuenchingLabel_Lv0_Mouth"},
    ["BaseCache_Nose"] = {["Any"]="QuenchingLabel_Lv0_Nose"},
    ["BaseCache_Spine"] = {["Any"]="QuenchingLabel_Lv0_Spine"},
    ["BaseCache_Spleen"] = {["Any"]="QuenchingLabel_Lv0_Spleen"},
    ["BaseCache_Stomach"] = {["Any"]="QuenchingLabel_Lv0_Stomach"},
    ["BaseCache_Throat"] = {["Any"]="QuenchingLabel_Lv0_Throat"},
}

local methods = {
    ["BPQuenchingMethods_1"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_1_1"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_2"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_3"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_4"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_5"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_6"] = {"Cache1", "Cache2", "Cache3", "Cache4"},
    ["BPQuenchingMethods_Sp1"] = {"Cache1", "Cache2", "Cache3", "Cache4", "Cache5"},
    ["BPQuenchingMethods_Sp2"] = {"Cache1", "Cache2", "Cache3", "Cache4", "Cache6"},
    ["BPQuenchingMethods_Sp3"] = {"Cache1", "Cache2", "Cache3", "Cache4", "Cache7"},
    ["SYS_DamageMethod"] = {"Cache1", "Cache2", "Cache3"},
}

local pools = {
    ["Cache1"] = {
        {"QuenchingLabel_Lv0_Base", "Any", {["Item_BodyPractice_ShengMingLv1"]=true, ["Item_BodyPractice_ShengMingLv2"]=true, ["Item_BodyPractice_ShengMingLv3"]=true}},
        {"QuenchingLabel_Lv1_A01_Huo", "Any", nil},
        {"QuenchingLabel_Lv1_A01_Jin", "Any", nil},
        {"QuenchingLabel_Lv1_A01_Mu", "Any", nil},
        {"QuenchingLabel_Lv1_A01_Shui", "Any", nil},
        {"QuenchingLabel_Lv1_A01_Tu", "Any", nil},
        {"QuenchingLabel_Lv1_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv1_B02_All", "Bone", nil},
        {"QuenchingLabel_Lv1_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv1_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv2_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Chun", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_DaYaoYuanJing", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Dong", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Qiu", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_SiHunZhiXi", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Xia", "Bone", nil},
        {"QuenchingLabel_Lv2_B02_DaYaoYuanJing", "Bone", nil},
        {"QuenchingLabel_Lv2_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Chun", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_DaYaoYuanJing", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Dong", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Qiu", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_WuHuiJingHua", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Xia", "Flesh", nil},
        {"QuenchingLabel_Lv2_F02_All", "Flesh", nil},
        {"QuenchingLabel_Lv2_F02_DaYaoYuanJing", "Flesh", nil},
        {"QuenchingLabel_Lv2_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Chun", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_DaYaoYuanJing", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Dong", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Qiu", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_SiHunZhiXi", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_WuHuiJingHua", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Xia", "Organ", nil},
        {"QuenchingLabel_Lv2_O02_DaYaoYuanJing", "Organ", nil},
        {"QuenchingLabel_Lv3_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_GuShouGuFen", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_SiHunZhiXi", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_WuXingZhiJing", "Bone", nil},
        {"QuenchingLabel_Lv3_B02_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv3_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_GuShouJingXue", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_WuHuiJingHua", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_WuXingZhiJing", "Flesh", nil},
        {"QuenchingLabel_Lv3_F02_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv3_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_SiHunZhiXi", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_WuHuiJingHua", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_WuXingZhiJing", "Organ", nil},
        {"QuenchingLabel_Lv3_O02_All", "Organ", nil},
    },
    ["Cache2"] = {
        {"QuenchingLabel_Lv0_Base", "Any", {["Item_BodyPractice_ShengMingLv2"]=true, ["Item_BodyPractice_ShengMingLv3"]=true}},
        {"QuenchingLabel_Lv2_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Chun", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_DaYaoYuanJing", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Dong", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Qiu", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_SiHunZhiXi", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv2_B01_Xia", "Bone", nil},
        {"QuenchingLabel_Lv2_B02_DaYaoYuanJing", "Bone", nil},
        {"QuenchingLabel_Lv2_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Chun", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_DaYaoYuanJing", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Dong", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Qiu", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_WuHuiJingHua", "Flesh", nil},
        {"QuenchingLabel_Lv2_F01_Xia", "Flesh", nil},
        {"QuenchingLabel_Lv2_F02_All", "Flesh", nil},
        {"QuenchingLabel_Lv2_F02_DaYaoYuanJing", "Flesh", nil},
        {"QuenchingLabel_Lv2_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Chun", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_DaYaoYuanJing", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Dong", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Qiu", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_SiHunZhiXi", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_WuHuiJingHua", "Organ", nil},
        {"QuenchingLabel_Lv2_O01_Xia", "Organ", nil},
        {"QuenchingLabel_Lv2_O02_DaYaoYuanJing", "Organ", nil},
        {"QuenchingLabel_Lv3_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_GuShouGuFen", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_SiHunZhiXi", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_WuXingZhiJing", "Bone", nil},
        {"QuenchingLabel_Lv3_B02_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv3_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_GuShouJingXue", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_WuHuiJingHua", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_WuXingZhiJing", "Flesh", nil},
        {"QuenchingLabel_Lv3_F02_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv3_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_SiHunZhiXi", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_WuHuiJingHua", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_WuXingZhiJing", "Organ", nil},
        {"QuenchingLabel_Lv3_O02_All", "Organ", nil},
        {"QuenchingLabel_Lv4_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv4_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv4_O01_All", "Organ", nil},
    },
    ["Cache3"] = {
        {"QuenchingLabel_Lv0_Base", "Any", {["Item_BodyPractice_ShengMingLv3"]=true}},
        {"QuenchingLabel_Lv3_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_EXHuo", "Bone", {["Item_BodyPractice_EXHuo"]=true}},
        {"QuenchingLabel_Lv3_B01_EXJin", "Bone", {["Item_BodyPractice_EXJin"]=true}},
        {"QuenchingLabel_Lv3_B01_EXMu", "Bone", {["Item_BodyPractice_EXMu"]=true}},
        {"QuenchingLabel_Lv3_B01_EXShui", "Bone", {["Item_BodyPractice_EXShui"]=true}},
        {"QuenchingLabel_Lv3_B01_EXTu", "Bone", {["Item_BodyPractice_EXTu"]=true}},
        {"QuenchingLabel_Lv3_B01_GuShouGuFen", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_JiaoLongYuanJing", "Bone", {["Item_BodyPractice_JiaoLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_B01_SiHunZhiXi", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_TaiYangJingHua", "Bone", {["Item_BodyPractice_TaiYang"]=true}},
        {"QuenchingLabel_Lv3_B01_TaiYinJingHua", "Bone", {["Item_BodyPractice_TaiYin"]=true}},
        {"QuenchingLabel_Lv3_B01_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_WuXingZhiJing", "Bone", nil},
        {"QuenchingLabel_Lv3_B01_XiongFengYuanJing", "Bone", {["Item_BodyPractice_XiongFengYuanJing"]=true}},
        {"QuenchingLabel_Lv3_B01_YongJiJingSui", "Bone", {["Item_BodyPractice_YongYe"]=true}},
        {"QuenchingLabel_Lv3_B01_ZhuLongYuanJing", "Bone", {["Item_BodyPractice_ZhuLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_B02_WuHuiJingHua", "Bone", nil},
        {"QuenchingLabel_Lv3_B02_ZhuLongYuanJing", "Bone", {["Item_BodyPractice_ZhuLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_EXHuo", "Flesh", {["Item_BodyPractice_EXHuo"]=true}},
        {"QuenchingLabel_Lv3_F01_EXJin", "Flesh", {["Item_BodyPractice_EXJin"]=true}},
        {"QuenchingLabel_Lv3_F01_EXMu", "Flesh", {["Item_BodyPractice_EXMu"]=true}},
        {"QuenchingLabel_Lv3_F01_EXShui", "Flesh", {["Item_BodyPractice_EXShui"]=true}},
        {"QuenchingLabel_Lv3_F01_EXTu", "Flesh", {["Item_BodyPractice_EXTu"]=true}},
        {"QuenchingLabel_Lv3_F01_GuShouJingXue", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_JiaoLongYuanJing", "Flesh", {["Item_BodyPractice_JiaoLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_F01_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_TaiYangJingHua", "Flesh", {["Item_BodyPractice_TaiYang"]=true}},
        {"QuenchingLabel_Lv3_F01_TaiYinJingHua", "Flesh", {["Item_BodyPractice_TaiYin"]=true}},
        {"QuenchingLabel_Lv3_F01_WuHuiJingHua", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_WuXingZhiJing", "Flesh", nil},
        {"QuenchingLabel_Lv3_F01_XiongFengYuanJing", "Flesh", {["Item_BodyPractice_XiongFengYuanJing"]=true}},
        {"QuenchingLabel_Lv3_F01_YongJiJingSui", "Flesh", {["Item_BodyPractice_YongYe"]=true}},
        {"QuenchingLabel_Lv3_F01_ZhuLongYuanJing", "Flesh", {["Item_BodyPractice_ZhuLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_F02_SiHunZhiXi", "Flesh", nil},
        {"QuenchingLabel_Lv3_F02_ZhuLongYuanJing", "Flesh", {["Item_BodyPractice_ZhuLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_EXHuo", "Organ", {["Item_BodyPractice_EXHuo"]=true}},
        {"QuenchingLabel_Lv3_O01_EXJin", "Organ", {["Item_BodyPractice_EXJin"]=true}},
        {"QuenchingLabel_Lv3_O01_EXMu", "Organ", {["Item_BodyPractice_EXMu"]=true}},
        {"QuenchingLabel_Lv3_O01_EXShui", "Organ", {["Item_BodyPractice_EXShui"]=true}},
        {"QuenchingLabel_Lv3_O01_EXTu", "Organ", {["Item_BodyPractice_EXTu"]=true}},
        {"QuenchingLabel_Lv3_O01_JiaoLongYuanJing", "Organ", {["Item_BodyPractice_JiaoLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_O01_SiHunZhiXi", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_TaiYangJingHua", "Organ", {["Item_BodyPractice_TaiYang"]=true}},
        {"QuenchingLabel_Lv3_O01_TaiYinJingHua", "Organ", {["Item_BodyPractice_TaiYin"]=true}},
        {"QuenchingLabel_Lv3_O01_WuHuiJingHua", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_WuXingZhiJing", "Organ", nil},
        {"QuenchingLabel_Lv3_O01_XiongFengYuanJing", "Organ", {["Item_BodyPractice_XiongFengYuanJing"]=true}},
        {"QuenchingLabel_Lv3_O01_YongJiJingSui", "Organ", {["Item_BodyPractice_YongYe"]=true}},
        {"QuenchingLabel_Lv3_O01_ZhuLongYuanJing", "Organ", {["Item_BodyPractice_ZhuLongYuanJing"]=true}},
        {"QuenchingLabel_Lv3_O02_All", "Organ", nil},
        {"QuenchingLabel_Lv3_O02_ZhuLongYuanJing", "Organ", {["Item_BodyPractice_ZhuLongYuanJing"]=true}},
        {"QuenchingLabel_Lv4_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv4_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv4_O01_All", "Organ", nil},
    },
    ["Cache4"] = {
        {"QuenchingLabel_Lv4_A01_JieMieJingHua", "Any", {["Item_BodyPractice_JieMie"]=true}},
        {"QuenchingLabel_Lv4_A01_TaiXuJingHua", "Any", {["Item_BodyPractice_TaiXu"]=true}},
        {"QuenchingLabel_Lv4_A01_XuanTianZiQi", "Any", {["Item_BodyPractice_XuanTian"]=true}},
        {"QuenchingLabel_Lv4_A02_JieMieJingHua", "Any", {["Item_BodyPractice_JieMie"]=true}},
        {"QuenchingLabel_Lv4_A02_TaiXuJingHua", "Any", {["Item_BodyPractice_TaiXu"]=true}},
        {"QuenchingLabel_Lv4_A02_XuanTianZiQi", "Any", {["Item_BodyPractice_XuanTian"]=true}},
        {"QuenchingLabel_Lv4_A03_JieMieJingHua", "Any", {["Item_BodyPractice_JieMie"]=true}},
        {"QuenchingLabel_Lv4_A03_TaiXuJingHua", "Any", {["Item_BodyPractice_TaiXu"]=true}},
        {"QuenchingLabel_Lv4_A03_XuanTianZiQi", "Any", {["Item_BodyPractice_XuanTian"]=true}},
        {"QuenchingLabel_Lv4_B01_All", "Bone", nil},
        {"QuenchingLabel_Lv4_B01_JiuYangZhenHua", "Bone", {["Item_BodyPractice_JiuYang"]=true}},
        {"QuenchingLabel_Lv4_B01_XuanYueZhenJing", "Bone", {["Item_BodyPractice_XuanYue"]=true}},
        {"QuenchingLabel_Lv4_F01_All", "Flesh", nil},
        {"QuenchingLabel_Lv4_F01_JiuYangZhenHua", "Flesh", {["Item_BodyPractice_JiuYang"]=true}},
        {"QuenchingLabel_Lv4_F01_XuanYueZhenJing", "Flesh", {["Item_BodyPractice_XuanYue"]=true}},
        {"QuenchingLabel_Lv4_O01_All", "Organ", nil},
        {"QuenchingLabel_Lv4_O01_JiuYangZhenHua", "Organ", {["Item_BodyPractice_JiuYang"]=true}},
        {"QuenchingLabel_Lv4_O01_XuanYueZhenJing", "Organ", {["Item_BodyPractice_XuanYue"]=true}},
    },
    ["Cache5"] = {
        {"QuenchingLabel_Special1", "Spine", nil},
    },
    ["Cache6"] = {
        {"QuenchingLabel_Special2", "Brain", nil},
    },
    ["Cache7"] = {
        {"QuenchingLabel_Special3", "Heart", nil},
    },
}

-- Public XiaWorld.g_emBodyPartKind ordinals, also returned by lightweight bridges.
local kindByNumber = {[0]="Virtual", "Bone", "Organ", "Flesh", "Meridian", "Any"}
local trainableKind = {Bone=true, Organ=true, Flesh=true}

local function parseKind(text)
    local token = text:match("^XiaWorld%.g_emBodyPartKind[%.:%s]+([%a%d]+)$") or text
    return kindByNumber[tonumber(token)] or token
end

local function enumName(value)
    local kind = type(value)
    if kind == "number" then return kindByNumber[value] end
    if kind == "string" then return parseKind(value) end
    if kind ~= "userdata" and kind ~= "table" then return end

    local ok, number = pcall(function() return value + 0 end)
    if ok and type(number) == "number" then return kindByNumber[number] end
    local name
    ok, name = pcall(function()
        local native = CS and CS.XiaWorld and CS.XiaWorld.g_emBodyPartKind
        if native then
            for _, name in pairs(kindByNumber) do
                if value == native[name] then return name end
            end
        end
    end)
    if ok and name then return name end
    local rendered
    ok, rendered = pcall(tostring, value)
    if ok then return parseKind(rendered) end
end

function catalog:PartKind(id, value)
    local known = bodyParts[id]
    local kind
    if value == nil then
        kind = known and known[1]
    else
        kind = enumName(value)
    end
    if trainableKind[kind] then return kind end
end

local function resolvePart(id, value, baseCache)
    local kind = catalog:PartKind(id, value)
    if not kind then return end
    local reference = bodyParts[id]
    if baseCache == nil then baseCache = reference and reference[2] or "BaseCache" end
    if baseCache == "" then baseCache = "BaseCache" end
    local rules = baseLabels[baseCache]
    return kind, rules and (rules[kind] or rules.Any)
end

function catalog:Get(id)
    return labels[id]
end

function catalog:BaseId(partName, kind, baseCache)
    local _, basic = resolvePart(partName, kind, baseCache)
    return basic
end

local function collect(result, pool, partName, kind, basic, item, preview)
    for _, rule in ipairs(pool) do
        local label, scope, items = rule[1], rule[2], rule[3]
        if (scope == "Any" or scope == kind or scope == partName)
            and (preview or not items or (item and items[item])) then
            if label == "QuenchingLabel_Lv0_Base" then label = basic end
            if label then result[label] = true end
        end
    end
end

-- Nil signals an unknown method or anatomy. It must never authorize auto-selection.
function catalog:Reachable(partName, kind, baseCache, method, item)
    local resolved, basic = resolvePart(partName, kind, baseCache)
    if not basic or not methods[method] then return nil end
    local result = {[basic]=true}
    for _, poolName in ipairs(methods[method]) do
        collect(result, pools[poolName], partName, resolved, basic, item, false)
    end
    return result
end

function catalog:List(partName, kind, baseCache)
    local resolved, basic = resolvePart(partName, kind, baseCache)
    if not basic or not resolved then return {} end
    local possible = {[basic]=true}
    for _, pool in pairs(pools) do
        collect(possible, pool, partName, resolved, basic, nil, true)
    end
    local result = {}
    for key in pairs(possible) do
        local def = labels[key]
        if def then
            result[#result + 1] = {id=def.id, name=def.name, max=def.max,
                rate=def.rate, group=def.group, basic=key == basic}
        end
    end
    table.sort(result, function(a, b)
        if a.basic ~= b.basic then return a.basic end
        if a.rate ~= b.rate then return a.rate < b.rate end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return result
end
