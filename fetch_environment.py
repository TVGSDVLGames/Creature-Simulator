import pathlib, json, urllib.request, urllib.parse, hashlib, time, concurrent.futures
ROOT=pathlib.Path(__file__).resolve().parent/"game"
P=ROOT/"environment"
P.mkdir(parents=True,exist_ok=True)
UA="WinterwoodAssetLab/1.0 (https://github.com/TVGSDVLGames/Creature-Simulator)"
def get(url):
 for i in range(3):
  try:
   with urllib.request.urlopen(urllib.request.Request(url,headers={"User-Agent":UA}),timeout=120) as r: return r.read()
  except Exception:
   if i==2: raise
   time.sleep(2**i)
def api(asset): return json.loads(get("https://api.polyhaven.com/files/"+asset))
def save(folder,name,entry):
 p=(folder/name).resolve()
 if not p.is_relative_to(folder.resolve()): raise ValueError("Unsafe source path")
 p.parent.mkdir(parents=True,exist_ok=True)
 data=get(entry["url"])
 if entry.get("md5") and hashlib.md5(data).hexdigest()!=entry["md5"]: raise ValueError("MD5 mismatch "+name)
 p.write_bytes(data)
 return {"path":"res://"+p.relative_to(ROOT).as_posix(),"sha256":hashlib.sha256(data).hexdigest(),"bytes":len(data),"url":entry["url"]}
def prop(asset):
 f=api(asset)["gltf"]
 # Select 1K for props to preserve 2K character and ground within browser budget.
 entry=f["1k"].get("gltf") or f["1k"].get("glb")
 folder=P/asset
 name=urllib.parse.unquote(entry["url"].split("/")[-1])
 rec=[save(folder,name,entry)]
 for dep,e in entry.get("include",{}).items(): rec.append(save(folder,dep,e))
 print("PROP_READY",asset,sum(x["bytes"] for x in rec),flush=True)
 return asset,{"scene":rec[0]["path"],"source":"https://polyhaven.com/a/"+asset,"resolution":"1k","files":rec}
ids=["barrel_03","wooden_military_crate","concrete_road_barrier_02","plastic_crate_01"]
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool: props=dict(pool.map(prop,ids))
floor={}
f=api("concrete_floor_02")
for name in ["diff","nor_gl","rough"]:
 variants=f[name]["2k"]
 entry=variants.get("jpg") or variants.get("png")
 if not entry: raise ValueError("Missing "+name)
 floor[name]=save(P/"ground",name+pathlib.Path(entry["url"]).suffix,entry)
sky_info=api("factory_yard")
# API HDRIs have hdr/exr format entries; use HDR for Godot's panoramic sky.
variant=sky_info.get("hdr",{}).get("2k",{})
if "hdr" in variant: sky_entry=variant["hdr"]
elif "url" in variant: sky_entry=variant
else:
 variant=sky_info.get("exr",{}).get("2k",{})
 sky_entry=variant.get("exr") or variant
if "url" not in sky_entry: raise ValueError("Missing 2K HDRI "+str(sky_info.keys()))
sky=save(P/"sky","factory_yard"+pathlib.Path(sky_entry["url"]).suffix,sky_entry)
manifest={"props":props,"floor":floor,"sky":sky}
(P/"manifest.json").write_text(json.dumps(manifest,indent=2))
(P/"CREDITS.txt").write_text("Original CC0 assets from Poly Haven: https://polyhaven.com\nFactory Yard HDRI; Concrete Floor 02; "+", ".join(ids)+"\n")
print("ENVIRONMENT_READY",len(props),flush=True)
