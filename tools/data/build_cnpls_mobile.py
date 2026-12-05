#!/usr/bin/env python3
"""Build a personal mobile language pack from Workshop item 3024068072.

Pass the unpacked Workshop item, the mobile game's Settings directory, and a
new output directory. The language and help text are read from the local copy.
Requires lxml for XML and Pillow for the Steam preview.
"""
import argparse
from collections import Counter
from io import BytesIO
import json
from pathlib import Path
import re

from lxml import etree
from PIL import Image


STEAM_ID = "3024068072"
LOCALE = "cnpls"
OFFICIAL_LOCALE = "OfficialEnglish"


def parse(path):
    parser = etree.XMLParser(resolve_entities=False, no_network=True, strip_cdata=False)
    document = etree.parse(str(path), parser)
    if document.docinfo.doctype:
        raise ValueError(f"unexpected document type in {path}")
    return document.getroot()


def xml_bytes(root):
    return etree.tostring(root, encoding="utf-8", xml_declaration=True, pretty_print=True)


def localizations(root):
    return {
        path.relative_to(root).as_posix().casefold(): path
        for path in root.rglob("*.xml")
    }


def text_key(node):
    return tuple(sorted(node.attrib.items()))


def trim_settings(source, baseline):
    """Keep matching native translation records and fields."""
    localized = parse(source)
    native = parse(baseline)
    if localized.tag != "Texts" or native.tag != "Texts":
        return None
    if localized.get("Type") != native.get("Type"):
        return None
    source_list = localized.find("List")
    if source_list is None:
        return None
    known = {text_key(node): node for node in native.findall("./List/Text")}
    for node in list(source_list):
        if not isinstance(node.tag, str):
            continue
        reference = known.get(text_key(node)) if node.tag == "Text" else None
        if reference is None:
            source_list.remove(node)
        else:
            fields = Counter(field.tag for field in reference if isinstance(field.tag, str))
            for field in list(node):
                if not isinstance(field.tag, str):
                    continue
                if fields[field.tag]:
                    fields[field.tag] -= 1
                else:
                    node.remove(field)
            if not any(isinstance(field.tag, str) for field in node):
                source_list.remove(node)
    return xml_bytes(localized) if source_list.findall("Text") else None


def dictionary(path):
    rows = path.read_text(encoding="utf-8-sig").split("\n")
    if not rows or rows[0] != "Key\tValue":
        raise ValueError(f"invalid language dictionary header in {path}")
    return [tuple(row.split("\t", 1)) for row in rows[1:] if row and "\t" in row]


def tokens(text):
    # Positional format fields and story names are required by the game.
    format_fields = re.findall(r"(?<!\{)\{(\d+)(?:,[+-]?\d+)?(?::[^{}]*)?\}(?!\})", text)
    story_names = re.findall(r"\[(?:[A-Z]\d*)?NAME\d*\b[^\]]*\]", text)
    return set(format_fields), Counter(story_names)


def trim_dictionary(source, baseline):
    known = {key for key, _ in dictionary(baseline)}
    rows = [(key, value) for key, value in dictionary(source) if key in known and tokens(key) == tokens(value)]
    result = "Key\tValue\n" + "".join(f"{key}\t{value}\n" for key, value in rows)
    return result.encode("utf-8"), len(rows)


def trim_ui(source, baseline):
    strings = parse(source)
    native = parse(baseline)
    if strings.tag != "resources" or native.tag != "resources":
        raise ValueError("unexpected UIText.xml structure")
    known = {node.get("name") for node in native.findall("string")}
    for node in list(strings):
        if not isinstance(node.tag, str) or node.tag != "string" or node.get("name") not in known:
            strings.remove(node)
    return xml_bytes(strings), len(strings.findall("string"))


def extra_help(path, settings):
    root = parse(path)
    entries = root.findall("./List/Help")
    names = {entry.get("Name") for entry in entries}
    if root.tag != "Helps" or not names or len(names) != len(entries):
        raise ValueError("invalid help entries")
    if any(not name or not name.startswith(LOCALE) for name in names):
        raise ValueError("help IDs must use the cnpls prefix")
    if any(entry.get("Root") and entry.get("Root") not in names for entry in entries):
        raise ValueError("help entry references missing parent")
    native_help = settings / "Ui" / "Help"
    for file in native_help.glob("*.xml"):
        overlap = {entry.get("Name") for entry in parse(file).findall("./List/Help")} & names
        if overlap:
            raise ValueError(f"help duplicates native IDs: {', '.join(sorted(overlap))}")
    return path.read_bytes(), len(entries)


def build(source, settings, destination):
    source = source.resolve()
    settings = settings.resolve()
    destination = destination.resolve()
    if destination == source or source in destination.parents or destination == settings or settings in destination.parents:
        raise ValueError("output must be outside the original Workshop item and game Settings")
    if destination.exists() and (not destination.is_dir() or any(destination.iterdir())):
        raise ValueError(f"output directory must be empty: {destination}")

    metadata = json.loads((source / "Info.json").read_text(encoding="utf-8-sig"))
    if str(metadata.get("ID")) != STEAM_ID or metadata.get("Name") != LOCALE:
        raise ValueError("select the original Steam Workshop item 3024068072")

    source_language = source / "Language" / LOCALE
    mobile_language = settings / "Language" / OFFICIAL_LOCALE
    source_settings = source_language / "Settings"
    mobile_settings = mobile_language / "Settings"
    available = localizations(mobile_settings)
    if not available:
        raise ValueError("expected the mobile game's Settings directory with its OfficialEnglish language files")

    files = {}
    language_path = Path("Language") / LOCALE
    tables = 0
    for relative, source_xml in sorted(localizations(source_settings).items()):
        original_mobile = available.get(relative)
        if original_mobile is not None:
            translation = trim_settings(source_xml, original_mobile)
            if translation:
                target = language_path / "Settings" / original_mobile.relative_to(mobile_settings)
                files[target] = translation
                tables += 1

    dictionary_rows = {}
    for name in ("CodeDictionary.txt", "MapStoryDictionary.txt"):
        files[language_path / name], dictionary_rows[name] = trim_dictionary(source_language / name, mobile_language / name)
    files[language_path / "UIText.xml"], ui_strings = trim_ui(
        source_language / "UIText.xml", mobile_language / "UIText.xml"
    )

    config = parse(source / "Language" / "Config.xml")
    entries = config.findall("./List/Language")
    if config.tag != "Languages" or len(entries) != 1 or entries[0].get("Name") != LOCALE:
        raise ValueError("unexpected Workshop language configuration")
    files[Path("Language/Config.xml")] = (source / "Language" / "Config.xml").read_bytes()
    files[Path("Settings/UI/Help/ACSChineseDetail.xml")], help_count = extra_help(
        source / "Settings" / "Ui" / "Help" / "Help.xml", settings
    )
    if not tables or not ui_strings or not all(dictionary_rows.values()):
        raise ValueError("no compatible content found for the mobile language")
    preview = BytesIO()
    with Image.open(source / "Preview.png") as cover:
        if cover.width != cover.height:
            raise ValueError("the Steam preview must be square")
        cover.save(preview, format="PNG")
    files[Path("Preview.png")] = preview.getvalue()
    files[Path("Info.json")] = (
        json.dumps(
            {
                "Name": "ACSChineseDetailFormal",
                "DisplayName": "中文文本细化 正式版 · 移动语言包",
                "Version": 1.0,
                "Desc": f"启用后在语言设置选择「文本细化中文」，重新进入游戏。收录 {tables} 张移动版匹配的静态文本表。帮助含原作「古书杂典」。",
                "Author": "Army of Ruhu（原作）、地卒幼子（工坊上传）／移动版整理",
                "UIPackage": None,
                "Dependencies": None,
            },
            ensure_ascii=False,
            indent=2,
        )
        + "\n"
    ).encode("utf-8")
    for relative, data in files.items():
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    return {
        "workshop_id": STEAM_ID,
        "workshop_version": metadata.get("Version"),
        "localized_tables": tables,
        "dictionary_rows": dictionary_rows,
        "ui_strings": ui_strings,
        "help_entries": help_count,
        "files": len(files),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Steam Workshop item directory")
    parser.add_argument("mobile_settings", type=Path, help="mobile baseline Settings directory")
    parser.add_argument("destination", type=Path, help="new or empty language-pack directory")
    args = parser.parse_args()
    print(json.dumps(build(args.source, args.mobile_settings, args.destination), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
