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
def flatten(obj,trail=()):
 if isinstance(obj,dict):
  if "url" in obj and isinstance(obj["url"],str): yield trail,obj
  for k,v in obj.items(): yield from flatten(v,trail+(str(k),))
 elif isinstance(obj,list):
  for i,v in enumerate(obj): yield from flatten(v,trail+(str(i),))
def choose(info,aliases,exts,res="2k"):
 candidates=[]
 for trail,e in flatten(info):
  url=urllib.parse.unquote(e["url"]).lower()
  suffix=pathlib.PurePosixPath(urllib.parse.urlparse(url).path).suffix
  if suffix not in exts: continue
  joined=" ".join(trail).lower()+" "+url
  if res not in joined: continue
  if not any(alias in joined for alias in aliases): continue
  candidates.append((exts.index(suffix),len(trail),e))
 if not candidates:
  print("ASSET_SCHEMA",list(info.keys()),[(t,x["url"]) for t,x in flatten(info)][:30],flush=True)
  raise ValueError("Missing source map "+str(aliases))
 return sorted(candidates,key=lambda x:(x[0],x[1]))[0][2]
floor={}
f=api("concrete_floor_02")
for name,aliases in [("diff",["diff","albedo","basecolor","base_color"]),("nor_gl",["nor_gl","normal_gl","normalgl","normal (opengl)"]),("rough",["rough"])]:
 entry=choose(f,aliases,[".jpg",".png"])
 floor[name]=save(P/"ground",name+pathlib.Path(entry["url"]).suffix,entry)
sky_info=api("factory_yard")
sky_entry=choose(sky_info,["factory_yard"],[".hdr",".exr"])
sky=save(P/"sky","factory_yard"+pathlib.Path(sky_entry["url"]).suffix,sky_entry)
# Download the original artist-made pistol model and dependencies.
def weapon(asset):
 variants=api(asset)["gltf"]
 res="2k" if "2k" in variants else "1k"
 entry=variants[res].get("gltf") or variants[res].get("glb")
 folder=P/asset
 name=urllib.parse.unquote(entry["url"].split("/")[-1])
 rec=[save(folder,name,entry)]
 for dep,e in entry.get("include",{}).items(): rec.append(save(folder,dep,e))
 print("WEAPON_MODEL_READY",asset,res,sum(x["bytes"] for x in rec),flush=True)
 return {"scene":rec[0]["path"],"source":"https://polyhaven.com/a/"+asset,"resolution":res,"files":rec}
weapons={"service_pistol":weapon("service_pistol")}
manifest={"props":props,"floor":floor,"sky":sky,"weapons":weapons}
(P/"manifest.json").write_text(json.dumps(manifest,indent=2))
(P/"CREDITS.txt").write_text("Original CC0 assets from Poly Haven: https://polyhaven.com\nFactory Yard HDRI; Concrete Floor 02; Service Pistol by Mateusz Sadek; "+", ".join(ids)+"\n")
print("ENVIRONMENT_READY",len(props),flush=True)
