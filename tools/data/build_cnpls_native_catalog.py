#!/usr/bin/env python3
"""Build the native-Chinese description overlay from a compatible mobile text pack."""

import argparse
from collections import Counter
from decimal import Decimal
import json
from pathlib import Path
import re

from build_cnpls_mobile import localizations, parse


# Match each localization record to the definition from the same mobile table.
# Only these top-level display fields are eligible for a runtime change.
SCOPES = (
    ("Item", "ThingDef/Item", "Thing", "ThingDefs", "ThingDef", ("Desc",)),
    ("Building", "ThingDef/Building", "Thing", "ThingDefs", "ThingDef", ("Desc",)),
    ("Esoterica", "Esoterica", "Other", "Esotericas", "Esoterica", ("Desc", "EffectDesc")),
    ("Gong", "Practice/Gong", "Other", "Gongs", "Gong", ("Desc",)),
)

CHARACTER_SCOPES = (
    ("Feature", "Npc/Features", "FeatureDefs", "Feature"),
    ("Experience", "Npc/Experience", "Experiences", "Experience"),
)
FIVE_ATTRIBUTES = ("神识", "根骨", "魅力", "悟性", "机缘")
SKILLS = {
    "Art": "雅艺", "Barrier": "护体", "Building": "版筑", "Cooking": "烹饪",
    "DanQi": "丹器", "DouFa": "斗法", "Fabao": "御器", "Farming": "农耕",
    "Fight": "战斗", "FightSkill": "术法", "Manual": "巧匠", "Medicine": "岐黄",
    "Mining": "金石", "Qi": "气感", "SocialContact": "处世",
}
PROPERTY_TITLES = {
    "MindStateBaseValue": "心境基础值",
    "NpcFight_BaseHitChance": "外门攻击命中",
    "NpcFight_BaseDodgeChance": "炼体战斗闪避",
    "FatigueConsumeConstant": "精力消耗倍率",
    "FatigueRecoveryConstant": "精力恢复倍率",
}
# The numeric modifiers come from mobile definitions. Extra behavior is
# added only where the game has a specific corresponding rule or event.
FEATURE_NOTES = {
    "SonOfDestiny": "在琼楼触发「琼楼探秘」时可进入天命阁，领取坤元乾坤刀。该奖励每个存档限领一次。",
    "LunHui_4": "精力消耗倍率的原始基值为 1，仅计此标签时为 0.25 倍。",
}
TALENT_GROUPS = ("ModifierDef/Properties/li", "Properties/li")


FORMAT_MARKERS = re.compile(
    r"(?<!\{)\{\d+(?:,[+-]?\d+)?(?::[^{}]*)?\}(?!\})|\[(?:[A-Z]\d*)?NAME\d*\b[^\]]*\]"
)
CONTROL_CHARACTERS = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f]")
WORKSHOP_FONT = "<font color=#B85A28>"


def table_entries(path, root_tag, node_tag, type_name=None):
    root = parse(path)
    if root.tag != root_tag or (type_name and root.get("Type") != type_name):
        raise ValueError(f"unexpected description table type in {path}")
    return root.findall(f"./List/{node_tag}")


def definition_key(node, scope, type_attr):
    name = node.get("Name")
    if not name:
        raise ValueError("description record is missing a native ID")
    if scope in ("Item", "Building"):
        return node.get(type_attr), name
    return scope, name


def single_field(node, name):
    fields = node.findall(name)
    if len(fields) == 1 and not len(fields[0]) and not fields[0].attrib:
        return fields[0].text


def refined_text(value):
    # Native descriptions use UBB. Map the Workshop's one additional
    # highlight style to the equivalent native tag.
    if value.count(WORKSHOP_FONT) != value.count("</font>"):
        raise ValueError("unbalanced Workshop description color markup")
    return value.replace(WORKSHOP_FONT, "[color=#B85A28]").replace("</font>", "[/color]")


def field_entry(original, refined):
    normalized = original.replace("\r\n", "\n").replace("\r", "\n").strip(" \t\n\r\f\v")
    encoded = normalized.encode("utf-8")
    checksum = 5381
    for byte in encoded:
        checksum = (checksum * 33 + byte) % 4294967296
    return {
        "originalLength": len(encoded),
        "originalChecksum": checksum,
        "refined": refined_text(refined),
    }


def collect_scope(language, native, scope):
    category, subdirectory, text_type, root_tag, node_tag, fields = scope
    language_tables = localizations(language / subdirectory)
    native_tables = localizations(native / subdirectory)
    if not language_tables or not native_tables:
        raise ValueError(f"missing {subdirectory} definition tables")

    catalog = {}
    skipped = Counter()
    for relative, translation in sorted(language_tables.items()):
        localized = table_entries(translation, "Texts", "Text", text_type)
        if relative not in native_tables:
            skipped["missing table"] += len(localized)
            continue
        known = {}
        for record in table_entries(native_tables[relative], root_tag, node_tag):
            key = definition_key(record, category, "Type")
            known.setdefault(key, []).append(record)
        for record in localized:
            key = definition_key(record, category, "sParam")
            matches = known.get(key, ())
            if key[0] != category or len(matches) != 1:
                skipped["missing or ambiguous ID"] += 1
                continue
            definition = matches[0]
            changes = {}
            for field in fields:
                original = single_field(definition, field)
                refined = single_field(record, field)
                if original is None or refined is None or not refined.strip() or original == refined:
                    continue
                if Counter(FORMAT_MARKERS.findall(original)) != Counter(FORMAT_MARKERS.findall(refined)):
                    skipped["format placeholders"] += 1
                    continue
                changes[field] = field_entry(original, refined)
            if not changes:
                continue
            name = key[1]
            if name in catalog:
                raise ValueError(f"duplicate runtime definition {category}/{name}")
            catalog[name] = changes
    return catalog, skipped


def signed(value):
    return format(value.normalize(), "+f")


def character_modifiers(definition, properties):
    rows = []
    attributes = definition.findtext("ModifierDef/BaseFive")
    if attributes:
        values = attributes.split(",")
        if len(values) != len(FIVE_ATTRIBUTES):
            raise ValueError(f'Unexpected attribute count on {definition.get("Name")}')
        for title, value in zip(FIVE_ATTRIBUTES, values):
            amount = Decimal(value)
            if amount:
                rows.append(f"{title} {signed(amount)} 点")
    for path in TALENT_GROUPS:
        for modifier in definition.findall(path):
            name = modifier.get("Name")
            prop = properties.get(name)
            if prop is None:
                continue
            title = PROPERTY_TITLES.get(name) or prop.findtext("DisplayName")
            if not title:
                continue
            display = prop.findtext("DisplayValue") or ""
            for dimension, affix in (("AddV", ""), ("AddP", "倍率"), ("BAddV", "基础值"), ("BAddP", "基础倍率")):
                amount = Decimal(modifier.get(dimension, "0"))
                if not amount:
                    continue
                if dimension.endswith("P"):
                    effect = f"{signed(amount * 100)}%"
                elif re.match(r"\{0:[pP]", display):
                    effect = f"{signed(amount * 100)} 个百分点"
                else:
                    unit = "℃" if "[temperature]" in display else re.sub(r"^\{0[^}]*\}", "", display)
                    effect = signed(amount) + (f" {unit}" if unit else "")
                label = title + (f"（{affix}）" if affix else "")
                rows.append(f"{label} {effect}")
    for skill in definition.findall("ModifierDef/Skills/li"):
        title = SKILLS.get(skill.get("Name"))
        if title:
            for dimension, label in (("Level", "等级"), ("LevelOver", "额外等级")):
                amount = Decimal(skill.get(dimension, "0"))
                if amount:
                    rows.append(f"{title}{label} {signed(amount)} 级")
    return rows


def collect_character_scope(language, native, scope, properties):
    category, subdirectory, root_tag, node_tag = scope
    language_tables = localizations(language / subdirectory)
    native_tables = localizations(native / subdirectory)
    catalog = {}
    for relative, path in sorted(native_tables.items()):
        localized = {}
        if relative in language_tables:
            localized = {
                node.get("Name"): single_field(node, "Desc")
                for node in table_entries(language_tables[relative], "Texts", "Text", "Other")
            }
        for definition in table_entries(path, root_tag, node_tag):
            original = single_field(definition, "Desc")
            name = definition.get("Name")
            if not name or not original or not original.strip():
                continue
            rows = character_modifiers(definition, properties)
            note = FEATURE_NOTES.get(name) if category == "Feature" else None
            if not rows and not note:
                continue
            if note:
                rows.append(note)
            description = original.rstrip() + "\n\n【实际影响】\n" + "\n".join(rows)
            change = field_entry(original, description)
            change["label"] = single_field(definition, "DisplayName")
            if localized.get(name) and localized[name].strip() != original.strip():
                localized_entry = field_entry(localized[name], description)
                change["localizedLength"] = localized_entry["originalLength"]
                change["localizedChecksum"] = localized_entry["originalChecksum"]
            if name in catalog:
                raise ValueError(f"duplicate runtime definition {category}/{name}")
            catalog[name] = {"Desc": change}
    return catalog


def lua_string(value):
    if CONTROL_CHARACTERS.search(value):
        raise ValueError("unsupported control character in description")
    return json.dumps(value, ensure_ascii=False)


def render(catalog):
    lines = [
        "-- Generated by build_cnpls_native_catalog.py from mobile definitions and the Chinese text pack.",
        "-- Guards use the UTF-8 byte length and checksum of the normalized native description.",
        'GameMain:GetMod("ACSCnplsNativeDescriptions").catalog = {',
    ]
    for category, records in catalog.items():
        lines.append(f"    {category} = {{")
        for name, fields in sorted(records.items()):
            lines.append(f"        [{lua_string(name)}] = {{")
            for field, change in fields.items():
                length = change["originalLength"]
                checksum = change["originalChecksum"]
                refined = lua_string(change["refined"])
                localized = ""
                if "localizedLength" in change:
                    localized = (
                        f' localizedLength = {change["localizedLength"]},'
                        f' localizedChecksum = {change["localizedChecksum"]},'
                    )
                if change.get("label"):
                    localized += f' label = {lua_string(change["label"])},'
                lines.append(
                    f"            {field} = {{ originalLength = {length}, originalChecksum = {checksum},"
                    f"{localized} refined = {refined} }},"
                )
            lines.append("        },")
        lines.append("    },")
    lines.append("}")
    return ("\n".join(lines) + "\n").encode("utf-8")


def build(package, mobile_settings):
    language = package / "Language" / "cnpls" / "Settings"
    catalog = {}
    skipped = Counter()
    for scope in SCOPES:
        category = scope[0]
        catalog[category], skipped_scope = collect_scope(language, mobile_settings, scope)
        skipped.update(skipped_scope)
    properties = {
        prop.get("Name"): prop
        for path in localizations(mobile_settings / "Property").values()
        for prop in table_entries(path, "Properties", "Property")
    }
    for scope in CHARACTER_SCOPES:
        catalog[scope[0]] = collect_character_scope(language, mobile_settings, scope, properties)
    if any(not records for records in catalog.values()):
        raise ValueError("expected matching descriptions in each supported definition group")
    return catalog, skipped


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("package", type=Path, help="mobile Chinese text pack root")
    cli.add_argument("mobile_settings", type=Path, help="mobile native Settings directory")
    cli.add_argument("output", type=Path, help="generated Lua script")
    cli.add_argument("--check", action="store_true", help="compare the output without rewriting it")
    args = cli.parse_args()

    catalog, skipped = build(args.package, args.mobile_settings)
    data = render(catalog)
    if args.check:
        if args.output.read_bytes() != data:
            raise SystemExit(f"generated catalog differs from {args.output}")
    else:
        args.output.write_bytes(data)
    print(json.dumps({
        "records": {category: len(records) for category, records in catalog.items()},
        "fields": sum(len(fields) for records in catalog.values() for fields in records.values()),
        "skipped": dict(skipped),
    }, indent=2))


if __name__ == "__main__":
    main()
