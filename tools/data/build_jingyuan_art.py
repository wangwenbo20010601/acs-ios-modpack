"""Use privately installed 1823019592 art in a local copy of the mobile mod."""
from argparse import ArgumentParser
import json
from pathlib import Path
from xml.etree import ElementTree as ET


GROUP = Path("Resources/Spr/ACSJingYuanGrass")
PLANT = Path("Settings/ThingDef/Plant/ACSJingYuanGrass.xml")
ITEM = Path("Settings/ThingDef/Item/ACSJingYuanGrass.xml")


def make_local(workshop, package):
    workshop, package = workshop.resolve(strict=True), package.resolve(strict=True)
    source_info = json.loads((workshop / "Info.json").read_text(encoding="utf-8-sig"))
    dest_info = json.loads((package / "Info.json").read_text(encoding="utf-8-sig"))
    assert str(source_info["ID"]) == "1823019592", "Choose the local Workshop directory for 更多的种植"
    assert dest_info["Name"] == "ACSCommunityIOS", "Choose an extracted copy of the main mobile package"
    assets = {}
    for name in ("jingyuancao", "jingyuancao2"):
        data = (workshop / "Resources/Spr/plant" / (name + ".png")).read_bytes()
        assert data[:8] == b"\x89PNG\r\n\x1a\n", name
        assets[name] = data

    def sprite(name):
        return (GROUP.relative_to("Resources") / (name + ".png")).as_posix()

    plant, item = ET.parse(package / PLANT), ET.parse(package / ITEM)
    p, i = plant.find("./List/ThingDef"), item.find("./List/ThingDef")
    assert p.get("Name") == "Sk_jingyuancao" and i.get("Name") == "Item_JingYuancao"
    p.find("TexPath").text = sprite("jingyuancao")
    p.find("Plant/RipedTexPath").text = sprite("jingyuancao2")
    i.find("TexPath").text = sprite("jingyuancao2")
    (package / GROUP).mkdir(parents=True, exist_ok=True)
    for name, data in assets.items():
        (package / GROUP / (name + ".png")).write_bytes(data)
    for file, tree in ((PLANT, plant), (ITEM, item)):
        tree.write(package / file, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--workshop", type=Path, required=True, help="Local Workshop mod 1823019592 directory")
    parser.add_argument("--package", type=Path, required=True, help="Extracted local copy of the mobile main package")
    args = parser.parse_args()
    make_local(args.workshop, args.package)
