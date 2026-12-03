"""Format the installed Sunflower Handbook for the game's native two-level help index."""
from pathlib import Path
import re

from lxml import etree as E

ROOT_IDS = {"XC1", "XC2", "XC3", "XC5"}
TEMPLATES = {"更多帮助1", "更多帮助2"}
MOBILE_NOTE = "游戏帮助收录 4 类、51 篇工坊攻略，各篇全文连续滚动，保留原版署名和更新来源。"
COLOR = re.compile(r"\[color=#[\da-fA-F]{6}\]|\[/color\]")
SOURCE = (
    '原版 · <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=1887170498">画面好难看《葵花手册》</a>\n'
    '更新 · <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=2546598335">林夜无霜（Sarinee）《葵花手册更新》1.7</a>'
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
    return E.tostring(xml, encoding="UTF-8", xml_declaration=True, pretty_print=True)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_bytes(format_help(args.source))
