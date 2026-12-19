"""Local study only. Run from the extracted Phase B Limb Kit directory.
Requires Node with @napi-rs/canvas and Python 3 with Pillow. No network.
Writes derived diagnostic clips into a new study16 folder.
"""
from pathlib import Path
import hashlib, json, subprocess, tempfile
from PIL import Image

source = Path("layers.cjs").read_bytes()
if hashlib.sha256(source).hexdigest() != "bbf49c785f081caad31b8563b6a78ab99474d58f40ad113e5de9901ed98d32ae":
    raise ValueError("Expected original limb kit 01 renderer")
# Use the artist's projected rig for the eight new bearings. Choose the
# adjacent available torso template. East's dedicated side rig is separate.
js = source.decode().replace("Math.atan2(.5*sin(d*PI/4),cos(d*PI/4))", "globalThis.bearing")
js = js[:js.index(" g.drawImage(await loadImage('East")] + """
 const vectors=[[6,1],[2,3],[-2,3],[-6,1],[-6,-1],[-2,-3],[2,-3],[6,-1]]
 for(let i=0;i<8;i++)for(let k=0;k<32;k++){
   let d=[1,1,3,4,4,5,7,7][i]
   source=inputs[d]
   globalThis.bearing=Math.atan2(vectors[i][1],vectors[i][0])
   meta.push({i,k,...pose(a,d,r,k,m[k])})
   let im=g.createImageData(160,160)
   new Uint32Array(im.data.buffer).set(dst)
   g.putImageData(im,k%8*160,(4*i+(k>>3))*160)
 }
 const path='study16/'+title
 fs.writeFileSync(path+process.argv[2]+'.png',atlas.toBuffer('image/png'))
 fs.writeFileSync(path+'.json',JSON.stringify(meta))
 }
}
})()
"""
dest=Path("study16")
dest.mkdir()
with tempfile.NamedTemporaryFile(dir=".",suffix=".cjs",delete=False) as f:
    f.write(js.encode())
try:
    for side in ("0","-1","1"):
        subprocess.run(["node",f.name,side],check=True)
finally:
    Path(f.name).unlink()
tracks={}
bank=json.loads(Path("joints.json").read_text())["clips"]
for stem in ("KnightWalk","KnightRun","ArcherWalk","ArcherRun"):
    for extra in (False, True):
        paths=([dest/(stem+i+".png") for i in ("1","-1","0")] if extra else
               [Path(i+stem+".png") for i in ("right","left","body")])
        layers=[Image.open(p).convert("RGBA") for p in paths]
        records=json.loads((dest/(stem+".json")).read_text())
        for d,name in enumerate("E SE S SW W NW N NE".split()):
            index=2*d+int(extra)
            key=stem+str(index)
            order=[0,1,2] if 4<index<12 else [1,0,2]
            strip=Image.new("RGBA",(1280,640))
            for side in order:
                strip.alpha_composite(layers[side].crop((0,640*d,1280,640*(d+1))))
            for part,layer in zip(("right","left","body"),layers):
                layer.crop((0,640*d,1280,640*(d+1))).save(dest/(key+part+".png"))
            strip.save(dest/(key+".png"))
            tracks[key]=[]
            for k in range(32):
                x,y=k%8*160,k//8*160
                if not strip.crop((x,y,x+160,y+160)).getbbox():
                    raise ValueError((key,k))
                row={}
                for sign,foot in [(1,"right"),(-1,"left")]:
                    if extra:
                        leg=next(t for t in records[32*d+k]["feet"] if t["s"]==sign)
                    else:
                        leg=bank[stem+"_"+name][k][foot]
                    ox,oy=(16,10) if extra else (0,0)
                    row[foot+"_joints"]={j:[leg[j][0]+ox,leg[j][1]+oy] for j in ("hip","knee","ankle")}
                    phase=(k+(16 if sign<0 else 0))%32
                    contact=("toe" if phase<12 else "") if stem.endswith("Run") else ("heel" if phase<12 else "toe" if phase<20 else "")
                    for point in ("heel","toe"):
                        u,v=leg[point]
                        row[foot+"_"+point]={"xy":[u+16,v+10] if extra else [u,v],"ground_contact":point==contact}
                tracks[key].append(row)
(dest/"contacts.json").write_text(json.dumps(tracks,allow_nan=False))
print(len(tracks),"strips, 32 samples each")
