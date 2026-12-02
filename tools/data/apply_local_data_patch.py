"""Apply metadata-only mobile conversion recipes to the owner's installed files.

Requires Python 3.8+, Pillow and lxml. Use --help for paths and options.
Outputs a new, separate folder. No downloads or Steam modifications.
"""
import argparse
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import re
import shutil
import tempfile

from lxml import etree as ET
from PIL import Image, ImageDraw, ImageFont
from format_sunflower_help import format_help

parser=argparse.ArgumentParser(description='Rebuild local Amazing Cultivation Simulator mobile data packages.')
parser.add_argument('--workshop',type=Path,required=True,help='Steam workshop/content/955900')
parser.add_argument('--game',type=Path,required=True,help='PC game directory (contains saves)')
parser.add_argument('--mobile-settings',type=Path,required=True,help='Official extracted Settings directory')
parser.add_argument('--out',type=Path,required=True,help='New output directory')
parser.add_argument('--ids',nargs='+',help='Optional Steam IDs or local-characters, local-blueprints')
parser.add_argument('--recipes',type=Path,default=Path(__file__).with_name('data-adaptation-deltas.json'))

def load(path):
    return json.loads(path.read_text('utf-8-sig'))

def write_json(path,value):
    path.write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')

def path_under(base, relative):
    root=base.resolve()
    if Path(relative).is_absolute() or '..' in Path(relative).parts:
        raise ValueError(relative)
    path=(root/relative).resolve()
    path.relative_to(root)
    return path

def xml_records(path):
    parser=ET.XMLParser(remove_blank_text=True,remove_comments=True,strip_cdata=False,resolve_entities=False,no_network=True)
    return ET.parse(str(path),parser).getroot()

def annotate(source, official_dir, dest):
    records={}
    for path in sorted(official_dir.glob('*.xml')):
        for row in xml_records(path).xpath('./List/*'):
            records[(row.tag,row.get('Name'))]=row
    source_root=xml_records(source)
    root=ET.Element(source_root.tag)
    children=ET.SubElement(root,'List')
    for row in source_root.xpath('./List/*[EffectDesc]'):
        original=records[(row.tag,row.get('Name'))]
        text=(row.findtext('EffectDesc') or '').replace('[size=10]','[size=16]').replace('#D06508','#CCFF66')
        if original.findtext('EffectDesc')==text:
            continue
        new=deepcopy(original)
        field=new.find('EffectDesc')
        if field is None:
            field=ET.SubElement(new,'EffectDesc')
        field.text=text
        children.append(new)
    dest.write_bytes(ET.tostring(root,encoding='UTF-8',xml_declaration=True,pretty_print=True))

def preview(source,dest,mid):
    if source:
        with Image.open(source) as image:
            icon=image.convert('RGBA')
            icon.thumbnail((384,384))
            side=max(icon.size)
            canvas=Image.new('RGBA',(side,side),(31,48,54,255))
            canvas.alpha_composite(icon,((side-icon.width)//2,(side-icon.height)//2))
            canvas.convert('RGB').save(dest)
    else:
        canvas=Image.new('RGB',(256,256),(36,61,62))
        draw=ImageDraw.Draw(canvas)
        draw.rounded_rectangle((20,20,235,235),radius=20,outline=(189,166,111),width=4)
        for label,y,size in [('ACS',72,44),('MOBILE',130,25),(mid[-6:].upper(),176,19)]:
            try:
                font=ImageFont.truetype('arial.ttf',size)
            except OSError:
                font=ImageFont.load_default()
            draw.text((128,y),label,font=font,fill=(232,222,182),anchor='mm')
        canvas.save(dest)

def build(item, args, root, mapping):
    mid=item['id']
    source={'local-characters':args.game/'saves/CreateReincarnation','local-blueprints':args.game/'saves/CreateBlueprint'}.get(mid,args.workshop/mid)
    for record in item['files']:
        inp=path_under(source,record['input']) if record['input'] else None
        dest=path_under(root/mid,record['output'])
        dest.parent.mkdir(parents=True,exist_ok=True)
        if inp and hashlib.sha256(inp.read_bytes()).hexdigest()!=record['source_sha256']:
            raise ValueError('PC file differs from the verified version: '+str(inp))
        op=record['op']
        if op=='copy':
            shutil.copyfile(inp,dest)
        elif op=='format-sunflower-help':
            dest.write_bytes(format_help(inp))
        elif op=='metadata':
            old=load(inp)
            name='AcsIos'+re.sub('[^A-Za-z0-9]','',mid)
            write_json(dest,dict(Name=name,DisplayName=item['name'],Desc=old.get('Desc','')+'\n移动适配：'+item['note'],Author=old.get('Author') or '未署名',UIPackage=None,Dependencies=None))
        elif op=='square-preview':
            preview(inp,dest,mid)
        elif op=='restore-character-row':
            lines=inp.read_text('utf-8-sig').splitlines()
            restored=record['row']
            if '\r' in restored or '\n' in restored or len(lines[0].split('\t'))!=len(restored.split('\t')):
                raise ValueError('Invalid restored character row')
            dest.write_bytes(('\n'.join(lines[:-1]+[restored])+'\n').encode('utf-8-sig'))
        elif op=='replace-background-ids':
            rows=inp.read_text('utf-8-sig').splitlines(keepends=True)
            text=''.join(re.sub(r'(?<![^\t\r\n])(?:'+'|'.join(mapping)+r')(?![^\t\r\n])',lambda m:mapping[m.group()],row) for row in rows)
            dest.write_text(text,encoding='utf-8-sig')
        elif op in ('append-distinct-mobile-names','annotate-mobile-esoterica'):
            official=path_under(args.mobile_settings,Path(record['output']).relative_to('Settings'))
            if op=='annotate-mobile-esoterica':
                annotate(inp,official.parent,dest)
            else:
                records=official.read_text('utf-8-sig').splitlines() if official.is_file() else []
                records.extend(inp.read_text('utf-8-sig').splitlines())
                values=dict.fromkeys(r for r in records if r.strip())
                dest.write_text('\n'.join(values)+'\n',encoding='utf-8')
        else:
            raise ValueError('Unknown operation '+op)

if __name__=='__main__':
    args=parser.parse_args()
    recipes=load(args.recipes)
    items=[item for item in recipes['packages'] if not args.ids or item['id'] in args.ids]
    if args.ids and {p['id'] for p in items}!=set(args.ids):
        parser.error('Unknown package ID.')
    if args.out.exists():
        parser.error('Output directory already exists. Choose a new folder.')
    if not args.mobile_settings.is_dir():
        parser.error('Official Settings directory is missing.')
    output=args.out.resolve()
    output.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as staging:
        root=Path(staging)/'result'
        for item in items:
            build(item,args,root,recipes['local_character_background_ids'])
        root.rename(output)
    print('Built {} packages in {}'.format(len(items),output))
