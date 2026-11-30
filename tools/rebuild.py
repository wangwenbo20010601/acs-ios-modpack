"""从已安装的工坊文件重建独立 iOS 模组。此工具只在电脑上运行。"""
from __future__ import annotations
import argparse, base64, hashlib, json
from pathlib import Path

def sha(data):
    return hashlib.sha256(data).hexdigest()

def under(base, rel):
    p=(base / rel).resolve()
    try:
        p.relative_to(base.resolve())
    except ValueError:
        raise ValueError("清单路径越界") from None
    return p

def rebuild(recipe, inputs, dest, preview):
    if dest.exists():
        raise FileExistsError(f"输出目录已经存在：{dest}")
    buffers={}
    for item in recipe["files"]:
        if "source" in item:
            b=under(inputs,item["source"]).read_bytes()
            if sha(b)!=item["base"]:
                raise ValueError("电脑端版本与移植基线不同："+item["source"])
        else:b=b""
        if item.get("cover"):out=preview.read_bytes()
        elif "parts" not in item:out=b
        else:
            chunks=[]
            for part in item["parts"]:
                if isinstance(part,str):chunks.append(base64.b64decode(part,validate=True))
                else:
                    start,size=part
                    if min(start,size)<0 or start+size>len(b):raise ValueError("无效的补丁区间")
                    chunks.append(b[start:start+size])
            out=b"".join(chunks)
        if sha(out)!=item["sha256"]:raise ValueError("结果校验未通过："+item["file"])
        buffers[under(dest,item["file"])]=out
    dest.mkdir(parents=True)
    for f,data in buffers.items():
        f.parent.mkdir(parents=True,exist_ok=True)
        with f.open("xb") as handle:handle.write(data)

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("steam_id");cli.add_argument("workshop",type=Path,help="该游戏的 workshop/content/955900 文件夹");cli.add_argument("dest",type=Path,help="尚不存在的输出文件夹")
    a=cli.parse_args()
    if not a.steam_id.isdigit():cli.error("请输入 Steam 物品的数字 ID")
    repo=Path(__file__).resolve().parents[1]
    recipe=json.loads((repo/"tools"/"recipes"/(a.steam_id+".json")).read_text(encoding="utf-8"))
    rebuild(recipe,a.workshop/a.steam_id,a.dest,repo/"Preview.png")
    print("已校验并写入",a.dest)
if __name__=="__main__":main()

