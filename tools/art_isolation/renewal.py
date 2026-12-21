"""Private offline build. Inputs are accepted 4.7.2 ZIPs and the reviewed media donor.
No code, remaps or executable are taken from the donor. Run outside the checkout.
Example: python renewal.py Campaign BASE.zip DONOR.zip EMPTY_DIR REVISION
"""
import argparse, hashlib, io, json, re, struct, zipfile
from pathlib import Path
from stage import HERE, require, sha, stage
from verify import canonical

BASE = {"Campaign":"9a79125334c7843653cb3e710c3e7ed2f1062fe4d3bd479bd64bde1001779202",
        "Centre":"0e51ef2d5a9272c25a5f71168a7c7085d4828161ced8cfe7d3d15780396eb781"}
DONOR = {"Campaign":"4cdfd94fdf6d6fa03c2608a1d4f184f70a658ea80e2226502b36cab1acc144e3",
         "Centre":"41863f1314204574751e3c33a54e42ab35b0baf241c4c1767106af02a9b4360b"}
EXE = "603bf6ebf49ebdf28b9050d996239ead12c92adb7bfb31799b88d790a0344539"
SCRIPTS = ("camp","character_creation","cinematic","dialogue/dialogue","oak_stream_view",
           "opening_screen","ornate_button","portrait_registry","trade_screen")


def read_pack(data):
    f = io.BytesIO(data)
    def read(fmt):
        return struct.unpack("<"+fmt,f.read(struct.calcsize("<"+fmt)))
    magic,v,major,minor,patch,flags,base,index = read("4s5I2Q")
    require((magic,v,major,minor,patch,flags,base)==(b"GDPC",4,4,7,2,2,112),"PCK format")
    require(base <= index < len(data) and not any(data[40:base]),"header")
    f.seek(index)
    names, entries, spans = set(), {}, []
    for _ in range(read("I")[0]):
        name = f.read(read("I")[0]).rstrip(b"\0").decode().removeprefix("res://")
        key = canonical(name)
        require(key not in names,"duplicate "+key)
        names.add(key)
        pos,n,digest,flags = read("QQ16sI")
        pos += base
        require(flags==0 and pos+n<=index,"bounds")
        payload = data[pos:pos+n]
        require(hashlib.md5(payload,usedforsecurity=False).digest()==digest,"checksum "+name)
        entries[name] = payload
        if n:
            spans.append((pos,pos+n))
    end = base
    for x,y in sorted(spans):
        require(x>=end and not any(data[end:x]),"overlap or gap")
        end = y
    require(not any(data[end:index]) and f.tell()==len(data),"trailing data")
    return entries


def repack(header,entries):
    data = bytearray(header[:112])
    table = bytearray(struct.pack("<I",len(entries)))
    for key,value in sorted(entries.items()):
        name = key.encode()
        name += bytes(-len(name)%4)
        table += struct.pack("<I",len(name))+name
        table += struct.pack("<QQ16sI",len(data)-112,len(value),
                             hashlib.md5(value,usedforsecurity=False).digest(),0)
        data += value
        data += bytes(-len(data)%16)
    struct.pack_into("<Q",data,32,len(data))
    return bytes(data+table)


def load(path,digest):
    raw = path.read_bytes()
    require(sha(raw)==digest,"unexpected input ZIP")
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        exe,pck = z.namelist()
        require(exe.endswith(".exe") and pck==exe[:-4]+".pck","unexpected pair")
        game = z.read(exe)
        require(sha(game)==EXE,"template")
        return game,z.read(pck)


def add_ford_sprites(entries, folder, registry):
    # The folder is a private digest store. Only explicitly bound Ford roles ship.
    roles = {}
    for cast, item in registry.items():
        actor = item["ford_actor"]
        if not actor:
            continue
        digest = item["sha256"]
        require(re.fullmatch("[0-9a-f]{64}",digest) and actor not in roles,"invalid sprite binding")
        path = folder/digest
        if not path.is_file():
            print("Marker fallback",cast)
            continue
        data = path.read_bytes()
        require(sha(data)==digest and data.startswith(b"\x89PNG") and
                struct.unpack(">II",data[16:24])==(512,256),"invalid sheet "+cast)
        entries["private/ford/"+digest+".bin"] = data
        roles[actor] = digest
    entries["private/ford/roles.json"] = json.dumps(roles,sort_keys=True).encode()


def build(profile,base,donor,out,revision,sprites=None,opening=None):
    import os
    require(re.fullmatch("[0-9a-f]{40}",revision),"game revision")
    os.environ["PZ_REVISION"]=revision
    out.mkdir(exist_ok=False)
    root = stage(HERE.parents[1],out/"clean",profile.lower())
    exe,raw = load(base,BASE[profile])
    entries = read_pack(raw)
    _,media = load(donor,DONOR[profile])
    media = read_pack(media)
    pins = json.loads((HERE/"renewal-media.json").read_text())[profile]
    require({k:sha(v) for k,v in media.items() if k.startswith("private/")}==pins,"media drift")
    for name in pins:
        entries[name] = media[name]
    entries["private/revision.txt"] = revision.encode()
    paths = ["scripts/"+s+".gd" for s in SCRIPTS]
    if opening:
        require(profile=="Campaign","opening cue is campaign only")
        recording = opening.read_bytes()
        require(sha(recording)=="140228604e285fb00946993caa67aeddc7f4b96d761ab7589b89f8cdaa5910ee",
                "unexpected opening recording")
        entries["private/opening/roots.ogg.bin"] = recording
        paths.append("scripts/atmosphere.gd")
    if sprites:
        add_ford_sprites(entries,sprites,json.loads((HERE/"bn3.json").read_text()))
        paths.append("scripts/ford/presentation/ford_view.gd")
    if profile=="Centre":
        if sprites:
            paths.append("dev/actor_inspector.gd")
        paths.extend("dev/centre/"+s+".gd" for s in ("menu","catalogue","narrative"))
    else:
        require(not any(k.startswith("dev/") for k in entries),"developer leak")
    for name in paths+["scenes/opening_screen.tscn"]:
        target = re.search(rb'path="res://([^"]+)"',entries.pop(name+".remap"))[1].decode()
        require(target.endswith((".gdc",".scn")),"unexpected remap")
        entries.pop(target)
        entries[name] = (root/name).read_bytes()
    entries["data/portraits.json"] = (root/"data/portraits.json").read_bytes()
    pck = repack(raw,entries)
    name = "Avereth-"+profile
    bundle = out/(name+".zip")
    payload = {name+".exe":exe,name+".pck":pck}
    with zipfile.ZipFile(bundle,"x") as z:
        for key,value in payload.items():
            z.writestr(zipfile.ZipInfo(key),value,compress_type=zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(bundle) as z:
        require(z.namelist()==list(payload) and z.read(name+".exe")==exe,"ZIP mismatch")
        require(read_pack(z.read(name+".pck"))==entries,"PCK mismatch")
    (out/"inventory.json").write_text(json.dumps({k:sha(v) for k,v in entries.items()},sort_keys=True,indent=2))
    print(profile, len(entries), "entries",sha(bundle.read_bytes()))


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("profile",choices=BASE)
    for key in ("base","donor","out"):
        parser.add_argument(key,type=Path)
    parser.add_argument("revision")
    parser.add_argument("--sprites",type=Path,help="private BN3 digest store")
    parser.add_argument("--opening",type=Path,help="approved original SCR-01 Ogg loop")
    build(**vars(parser.parse_args()))
