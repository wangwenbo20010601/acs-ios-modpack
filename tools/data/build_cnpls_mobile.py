#!/usr/bin/env python3
"""Build the mobile Chinese language patch from its local Workshop source.

Pass the unpacked Workshop item, the mobile game's Settings directory, and a
new output directory. The language and help text are read from the local copy.
Requires lxml for XML and Pillow for the Steam preview.
"""
import argparse
from collections import Counter
from copy import deepcopy
from io import BytesIO
import json
from pathlib import Path
import re

from lxml import etree
from PIL import Image


SOURCES = {
    "3024068072": "cnpls",
    "3812523179": "cnpls_easy",
    "3823327755": "cnpls_easy",
}
LOCALE = "cnpls"
OFFICIAL_LOCALE = "OfficialEnglish"
PACK_VERSION = 1.1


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
                    if (
                        node.get("Name") == "Story_TianJi" and field.tag == "Desc"
                        and (field.text or "").startswith("[NAME]来到奇特空洞。")
                        and not tokens(reference.findtext("Desc") or "")[1]
                    ):
                        # The mobile cave description is shown without a character.
                        field.text = etree.CDATA(field.text.replace(
                            "[NAME]来到奇特空洞。", "这里是一处奇特空洞。", 1
                        ))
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
    native = dict(dictionary(baseline))
    localized = {
        key: value for key, value in dictionary(source)
        if key in native and value and tokens(key) == tokens(value)
    }
    # These keys are the game's original Chinese text. An explicit entry
    # keeps the mobile loader from substituting the built-in English value
    # for UI and event lines which the PC workshop version did not include.
    for key in native.keys() - localized.keys():
        if re.search(r"[\u3400-\u9fff]", key):
            localized[key] = key
    rows = [(key, localized[key]) for key in native if key in localized]
    result = "Key\tValue\n" + "".join(f"{key}\t{value}\n" for key, value in rows)
    return result.encode("utf-8"), len(rows)


def trim_ui(source, baseline, supplement):
    strings = parse(source)
    native = parse(baseline)
    if strings.tag != "resources" or native.tag != "resources":
        raise ValueError("unexpected UIText.xml structure")
    known = {node.get("name"): node for node in native.findall("string")}
    localized = {
        node.get("name"): node
        for node in strings.findall("string")
        if node.get("name") in known and (node.text or "").strip()
    }
    result = etree.Element("resources")
    added = 0
    for name, reference in known.items():
        baseline_text = reference.text or ""
        node = localized.get(name)
        if node is not None and tokens(node.text) == tokens(baseline_text):
            result.append(deepcopy(node))
            continue
        candidate = supplement.get(name)
        if candidate and tokens(candidate) != tokens(baseline_text):
            raise ValueError(f"UI placeholders differ for {name}")
        # Certain entries in the official English table are already Chinese.
        if candidate is None and re.search(r"[\u3400-\u9fff]", baseline_text):
            candidate = baseline_text
        if candidate:
            translated = etree.SubElement(result, "string", **reference.attrib)
            translated.text = candidate
            added += 1
    return xml_bytes(result), len(result), added


def extra_help(path, settings, source_locale):
    root = parse(path)
    entries = root.findall("./List/Help")
    names = {entry.get("Name") for entry in entries}
    if root.tag != "Helps" or not names or len(names) != len(entries):
        raise ValueError("invalid help entries")
    if any(not name or not name.startswith(source_locale) for name in names):
        raise ValueError("unexpected help ID prefix")
    if any(entry.get("Root") and entry.get("Root") not in names for entry in entries):
        raise ValueError("help entry references missing parent")
    for entry in entries:
        for attr in ("Name", "Root"):
            if attr in entry.attrib:
                entry.set(attr, LOCALE + entry.get(attr)[len(source_locale):])
    names = {entry.get("Name") for entry in entries}
    native_help = settings / "Ui" / "Help"
    for file in native_help.glob("*.xml"):
        overlap = {entry.get("Name") for entry in parse(file).findall("./List/Help")} & names
        if overlap:
            raise ValueError(f"help duplicates native IDs: {', '.join(sorted(overlap))}")
    return xml_bytes(root), len(entries)


def build(source, settings, destination, ui_supplement=None, previous_mobile_pack=None):
    source = source.resolve()
    settings = settings.resolve()
    destination = destination.resolve()
    input_dirs = [source, settings]
    if previous_mobile_pack is not None:
        previous_mobile_pack = previous_mobile_pack.resolve()
        input_dirs.append(previous_mobile_pack)
    if any(directory == destination or directory in destination.parents for directory in input_dirs):
        raise ValueError("output must be outside the input directories")
    if destination.exists() and (not destination.is_dir() or any(destination.iterdir())):
        raise ValueError(f"output directory must be empty: {destination}")

    metadata = json.loads((source / "Info.json").read_text(encoding="utf-8-sig"))
    steam_id = str(metadata.get("ID"))
    source_locale = SOURCES.get(steam_id)
    if source_locale is None or metadata.get("Name") != source_locale:
        raise ValueError("select the original Steam Workshop Chinese text pack or its repair edition")

    source_language = source / "Language" / source_locale
    mobile_language = settings / "Language" / OFFICIAL_LOCALE
    source_settings = source_language / "Settings"
    mobile_settings = mobile_language / "Settings"
    available = localizations(mobile_settings)
    if not available:
        raise ValueError("expected the mobile game's Settings directory with its OfficialEnglish language files")

    files = {}
    language_path = Path("Language") / LOCALE
    source_tables = localizations(source_settings)
    if previous_mobile_pack is not None:
        previous_info = json.loads((previous_mobile_pack / "Info.json").read_text(encoding="utf-8-sig"))
        if previous_info.get("Name") != "ACSChineseDetailFormal":
            raise ValueError("select an earlier release of the mobile Chinese text pack")
        previous_tables = localizations(previous_mobile_pack / language_path / "Settings")
        for relative, path in previous_tables.items():
            source_tables.setdefault(relative, path)

    tables = 0
    for relative, source_xml in sorted(source_tables.items()):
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
    supplement = {}
    default_supplement = Path(__file__).with_name("cnpls_mobile_ui.json")
    if ui_supplement is None and default_supplement.is_file():
        ui_supplement = default_supplement
    if ui_supplement is not None:
        supplement = json.loads(ui_supplement.read_text(encoding="utf-8"))
        if not isinstance(supplement, dict) or any(
            not isinstance(key, str) or not isinstance(value, str) for key, value in supplement.items()
        ):
            raise ValueError("UI supplement must map mobile keys to text")
    files[language_path / "UIText.xml"], ui_strings, ui_added = trim_ui(
        source_language / "UIText.xml", mobile_language / "UIText.xml", supplement
    )

    config = parse(source / "Language" / "Config.xml")
    entries = config.findall("./List/Language")
    if config.tag != "Languages" or len(entries) != 1 or entries[0].get("Name") != source_locale:
        raise ValueError("unexpected Workshop language configuration")
    # Keep the installed mobile locale ID after switching the Workshop source.
    # Players who selected version 1.0 can load the repaired locale in place.
    entries[0].set("Name", LOCALE)
    locale_name = entries[0].findtext("DisplayName")
    files[Path("Language/Config.xml")] = xml_bytes(config)
    files[Path("Settings/UI/Help/ACSChineseDetail.xml")], help_count = extra_help(
        source / "Settings" / "Ui" / "Help" / "Help.xml", settings, source_locale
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
                "DisplayName": f"{locale_name} · 移动语言包",
                "Version": PACK_VERSION,
                "Desc": f"启用后在语言设置选择「{locale_name}」，重新进入游戏。收录 {tables} 张静态文本表和 {ui_strings} 条界面文案。",
                "Author": "Army of Ruhu（原作）、地卒幼子（工坊上传）、矫情的易大师（C 系列改编）、齐云（修复版）／移动版整理",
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
        "workshop_id": steam_id,
        "workshop_version": metadata.get("Version"),
        "localized_tables": tables,
        "dictionary_rows": dictionary_rows,
        "ui_strings": ui_strings,
        "ui_added": ui_added,
        "help_entries": help_count,
        "files": len(files),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Steam Workshop item directory")
    parser.add_argument("mobile_settings", type=Path, help="mobile baseline Settings directory")
    parser.add_argument("destination", type=Path, help="new or empty language-pack directory")
    parser.add_argument("--ui-supplement", type=Path, help="mobile UI keys with Chinese text, in JSON")
    parser.add_argument("--previous-mobile-pack", type=Path,
                        help="keep compatible tables missing from the new Workshop edition")
    args = parser.parse_args()
    print(json.dumps(build(args.source, args.mobile_settings, args.destination,
                           args.ui_supplement, args.previous_mobile_pack),
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
