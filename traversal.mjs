import { loadMocap } from './mocap.mjs';
import { quat, vec3 } from 'gl-matrix';
import { mkdir,writeFile,readdir } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
const sources=[
 ['ual1','https://opengameart.org/sites/default/files/universal_animation_librarystandard.zip'],
 ['ual2','https://opengameart.org/sites/default/files/universal_animation_library_2standard.zip']
];
let docs;
const norm=n=>n.toLowerCase().replace(/[^a-z0-9]/g,'');
const normTarget=n=>norm(n).replace(/^bip01/,'');
function role(n,target=false){
 let v=target?normTarget(n):norm(n).replace(/^(mixamorig|armature|bip01|def)/,'');
 const center={hips:'hips',hip:'hips',pelvis:'hips',spine:'spine1',spine1:target?'spine2':'spine1',spine001:'spine1',spine002:'spine2',spine003:'spine3',spine01:'spine1',spine2:target?'spine3':'spine2',spine02:'spine2',spine3:'spine3',spine03:'spine3',chest:'spine2',upperchest:'spine3',neck:'neck',neck01:'neck',head:'head'};
 if(center[v])return center[v];
 let side='';
 if(target&&/^[lr]/.test(v)){side=v[0];v=v.slice(1);}
 else if(v.startsWith('left')){side='l';v=v.slice(4)}
 else if(v.startsWith('right')){side='r';v=v.slice(5)}
 else if(/[lr]$/.test(v)){side=v.slice(-1);v=v.slice(0,-1)}
 else if(/^[lr]/.test(v)){side=v[0];v=v.slice(1)}
 if(!side)return '';
 const limbs={clavicle:'shoulder',collar:'shoulder',shoulder:'shoulder',upperarm:'upperarm',arm:'upperarm',lowerarm:'forearm',forearm:'forearm',hand:'hand',wrist:'hand',thigh:'thigh',upleg:'thigh',upperleg:'thigh',calf:'calf',shin:'calf',leg:'calf',lowerleg:'calf',foot:'foot',ankle:'foot',toe:'toe',toe0:'toe',toebase:'toe',ball:'toe'};
 return limbs[v]?side+limbs[v]:'';
}
async function scan(dir){const out=[];for(const d of await readdir(dir,{withFileTypes:true})){const p=path.join(dir,d.name);if(d.isDirectory())out.push(...await scan(p));else out.push(p)}return out}
async function getDocs(io,get){
 if(docs)return docs;
 docs=[];
 for(const [id,url] of sources){
  const folder='cache/'+id;
  await mkdir(folder,{recursive:true});
  await writeFile(folder+'/source.zip',await get(url));
  execFileSync('unzip',['-qo',folder+'/source.zip','-d',folder]);
  const files=await scan(folder);
  const file=files.find(p=>/UAL[12]_Standard\.glb$/i.test(p))??files.find(p=>/animationlibrary.*godot.*standard\.glb$/i.test(p))??files.find(p=>/animationlibrary.*godot.*standard\.gltf$/i.test(p))??files.find(p=>/\.glb$/i.test(p)&&/standard/i.test(p)&&!/\bRM\b|_RM|mannequin/i.test(path.basename(p)));
  if(!file)throw Error('No original animation file '+id+' '+files.join(' '));
  const doc=await io.read(file);
  console.log('UAL_SOURCE',file,doc.getRoot().listAnimations().map(a=>a.getName()).join(','));
  docs.push(doc);
 }
 docs.push(...await loadMocap(io,get));
 return docs;
}
const Q=()=>quat.create(),V=()=>vec3.create();
function getParent(n){return n.getParentNode()}
function mul(a,b){return quat.multiply(Q(),a,b)}
function inv(a){return quat.invert(Q(),a)}
function evalTrack(s,t,type){
 const input=s.getInput(),output=s.getOutput(),ts=input.getArray();let i=0;
 while(i+1<ts.length&&ts[i+1]<t)i++;
 const j=Math.min(i+1,ts.length-1),u=j===i?0:Math.max(0,Math.min(1,(t-ts[i])/(ts[j]-ts[i])));
 const a=output.getElement(i,[]),b=output.getElement(j,[]);
 return type==='rotation'?quat.normalize(Q(),quat.slerp(Q(),a,b,u)):vec3.lerp(V(),a,b,u);
}
export async function addTraversal(targetDoc,io,get){
 const libraries=await getDocs(io,get),root=targetDoc.getRoot(),buffer=root.listBuffers()[0]??targetDoc.createBuffer();
 const targetNodes=root.listSkins()[0].listJoints();
 const targetMap=new Map(targetNodes.map(n=>[role(n.getName(),true),n]).filter(x=>x[0]));
 console.log('TARGET_ROLES',JSON.stringify([...targetMap].map(([r,n])=>[r,n.getName()])));
 const specs={
  crouch_idle:['Crouch_Idle_Loop'],
  crouch_walk:['Crouch_Fwd_Loop','Crouch_Walk_Loop'],
  jump_start:['Jump_Start','NinjaJump_Start'],
  jump_air:['Jump_Loop','Jump_Idle_Loop','NinjaJump_Idle_Loop'],
  jump_land:['Jump_Land','NinjaJump_Land'],
  mantle:['ClimbUp_1m','Climb_Up_1m','ClimbUp1m','ClimbUp_1m_RM'],
  roll:['Roll'],
  punch:['CMU_Jab'],
  punch_cross:['CMU_Cross'],
  pickup:['PickUp_Table'],
  carry:['Walk_Carry_Loop'],
  hook:['CMU_Hook'],
  hit_chest:['Hit_Chest'],
  hit_head:['Hit_Head'],
  hit_heavy:['Hit_Knockback'],
  throw_overhand:['OverhandThrow'],
  front_kick:['CMU_Front_Kick'],
  roundhouse:['CMU_Roundhouse'],
  pickup_ground:['CMU_Ground_Pickup'],
  vault:['Parkour_Vault'],
  pistol_idle:['Pistol_Idle_Loop'],
  pistol_aim:['Pistol_Aim_Neutral'],
  pistol_fire:['Pistol_Shoot'],
  pistol_reload:['Pistol_Reload']
 };
 const result=[];
 for(const [name,aliases] of Object.entries(specs)){
  let source,clip;
  for(const lib of libraries){
   clip=lib.getRoot().listAnimations().find(a=>aliases.some(x=>norm(x)===norm(a.getName())));
   if(clip){source=lib;break;}
  }
  if(!clip&&name==='vault'){console.warn('No dedicated vault source; not enabling vault');continue;}
  if(!clip)throw Error('No authored clip '+name+' '+aliases.join(','));
  const nodes=source.getRoot().listNodes();
  const joints=source.getRoot().listSkins()[0]?.listJoints()??nodes;
  const smap=new Map(joints.map(n=>[role(n.getName()),n]).filter(x=>x[0]));
  const pairs=[...targetMap].filter(([r])=>smap.has(r));
  console.log('RETARGET_ROLES',name,JSON.stringify(pairs.map(([r,n])=>[r,smap.get(r).getName(),n.getName()])));
  const missing=['hips','lupperarm','rupperarm','lthigh','rthigh','lcalf','rcalf','lfoot','rfoot'].filter(req=>!pairs.some(([r])=>r===req));
  if(missing.length&&name==='vault'){console.warn('Vault skeleton incompatible',missing);continue;}
  if(missing.length)throw Error('Missing required joints '+missing+' '+JSON.stringify(joints.map(n=>n.getName())));
  const channels=new Map();let duration=0;
  for(const ch of clip.listChannels()){
   const node=ch.getTargetNode(),type=ch.getTargetPath();
   if(!['rotation','translation'].includes(type))continue;
   if(!channels.has(node))channels.set(node,{});
   channels.get(node)[type]=ch.getSampler();
   duration=Math.max(duration,ch.getSampler().getInput().getMax([])[0]);
  }
  let startTime=0;
  if(name==='vault'&&duration>6.0){startTime=3.50;duration=Math.min(duration,5.85)-startTime;}
  // World-space rest-pose delta, aligned by left/right shoulder axis.
  const restS=new Map(),restT=new Map();
  for(const n of nodes)restS.set(n,quat.normalize(Q(),n.getWorldRotation()));
  for(const n of targetNodes)restT.set(n,quat.normalize(Q(),n.getWorldRotation()));
  const shoulderAxis=(m)=>{const a=m.get('lupperarm').getWorldTranslation(),b=m.get('rupperarm').getWorldTranslation();const d=vec3.subtract(V(),a,b);d[1]=0;return vec3.normalize(d,d);};
  const align=quat.rotationTo(Q(),shoulderAxis(smap),shoulderAxis(targetMap));
  const alignInv=inv(align);
  const frames=Math.max(2,Math.ceil(duration*30)+1),times=new Float32Array(frames);
  const rotations=new Map(pairs.map(([r,n])=>[n,new Float32Array(frames*4)]));
  const hipsT=targetMap.get('hips'),hipsS=smap.get('hips'),pos=new Float32Array(frames*3);
  const srcRestHip=hipsS.getWorldTranslation(),tgtRestHip=hipsT.getWorldTranslation();
  const scale=Math.max(0.2,Math.min(5,Math.abs(tgtRestHip[1]/Math.max(0.01,Math.abs(srcRestHip[1])))));
  const invHipParent=inv(getParent(hipsT)?.getWorldRotation()??Q());
  const hipsLocal=hipsT.getTranslation();
  let firstHip=null;
  for(let frame=0;frame<frames;frame++){
   const localTime=duration*frame/(frames-1);const t=startTime+localTime;times[frame]=localTime;
   const sg=new Map(),sp=new Map();
   function sourceWorld(n){
    if(!n)return Q();
    if(sg.has(n))return sg.get(n);
    const ch=channels.get(n);
    const local=ch?.rotation?evalTrack(ch.rotation,t,'rotation'):n.getRotation();
    const q=quat.normalize(Q(),mul(sourceWorld(getParent(n)),local));sg.set(n,q);return q;
   }
   function sourcePos(n){
    if(!n)return V();
    if(sp.has(n))return sp.get(n);
    const ch=channels.get(n);
    const v=ch?.translation?evalTrack(ch.translation,t,'translation'):n.getTranslation();
    const parent=getParent(n);
    const scaled=vec3.multiply(V(),v,parent?.getWorldScale()??[1,1,1]);
    const p=vec3.add(V(),sourcePos(parent),vec3.transformQuat(V(),scaled,sourceWorld(parent)));sp.set(n,p);return p;
   }
   const desired=new Map();
   for(const [r,n] of pairs){
    const src=smap.get(r),delta=mul(sourceWorld(src),inv(restS.get(src)));
    desired.set(n,quat.normalize(Q(),mul(mul(mul(align,delta),alignInv),restT.get(n))));
   }
   // Correct actual limb direction, not just rest-rotation delta. A/T pose differences otherwise fold arms into torso.
   const links={lupperarm:'lforearm',rupperarm:'rforearm',lforearm:'lhand',rforearm:'rhand',lthigh:'lcalf',rthigh:'rcalf',lcalf:'lfoot',rcalf:'rfoot'};
   for(const [r,end] of Object.entries(links)){
    const n=targetMap.get(r),child=targetMap.get(end),sn=smap.get(r),sc=smap.get(end);
    if(!n||!child||!sn||!sc||!desired.has(n))continue;
    const restDirection=vec3.subtract(V(),child.getWorldTranslation(),n.getWorldTranslation());
    const localDirection=vec3.transformQuat(V(),restDirection,inv(restT.get(n)));
    const predicted=vec3.normalize(V(),vec3.transformQuat(V(),localDirection,desired.get(n)));
    const goal=vec3.normalize(V(),vec3.transformQuat(V(),vec3.subtract(V(),sourcePos(sc),sourcePos(sn)),align));
    if(vec3.length(predicted)>0.9&&vec3.length(goal)>0.9)desired.set(n,quat.normalize(Q(),mul(quat.rotationTo(Q(),predicted,goal),desired.get(n))));
   }
   // Use source knuckle direction and a stable forearm-relative wrist basis.
   // This avoids twisting the wrist when transferring different bind poses.
   for(const side of ['l','r']){
    const hand=targetMap.get(side+'hand'),fore=targetMap.get(side+'forearm');
    const sh=smap.get(side+'hand'),sf=smap.get(side+'forearm');
    if(!hand||!fore||!sh||!sf||!desired.has(fore))continue;
    const label=side==='l'?'Left':'Right';
    const finger=nodes.find(n=>n.getName()===label+'HandIndex1')??nodes.find(n=>norm(n.getName()).includes(side+'finger1'));
    const bases=targetNodes.filter(n=>new RegExp('^bip01'+side+'finger[1-4]{if(!n)return Q();if(desired.has(n))return desired.get(n);return mul(targetWorld(getParent(n)),n.getRotation());}
   for(const [r,n] of pairs){
    let local=quat.normalize(Q(),mul(inv(targetWorld(getParent(n))),desired.get(n)));
    const a=rotations.get(n);
    if(frame&&quat.dot(local,a.subarray((frame-1)*4,frame*4))<0)local=quat.scale(Q(),local,-1);
    a.set(local,frame*4);
   }
   const h=sourcePos(hipsS);if(!firstHip)firstHip=vec3.clone(h);
   const base=name.startsWith('crouch')?srcRestHip:firstHip;
   let y=(h[1]-base[1])*scale;
   // World movement is collision driven. Keep only modest animated hip bob.
   if(name==='mantle'||name==='vault')y=0;
   y=Math.max(-0.55,Math.min(0.16,y));
   if(['roll','front_kick','roundhouse','pickup_ground','punch','punch_cross','hook'].includes(name)){
    const positions=new Map();
    function posedPosition(n){
     if(!n)return V();
     if(positions.has(n))return positions.get(n);
     const parent=getParent(n);
     const local=vec3.multiply(V(),n.getTranslation(),parent?.getWorldScale()??[1,1,1]);
     const p=vec3.add(V(),posedPosition(parent),vec3.transformQuat(V(),local,targetWorld(parent)));
     positions.set(n,p);return p;
    }
    const contacts=name==='roll'?{hips:0.12,spine1:0.14,spine2:0.14,spine3:0.15,head:0.105,lhand:0.045,rhand:0.045,lforearm:0.055,rforearm:0.055,lfoot:0.065,rfoot:0.065,ltoe:0.025,rtoe:0.025,lcalf:0.045,rcalf:0.045}:{lfoot:0.065,rfoot:0.065,ltoe:0.025,rtoe:0.025};
    let lowest=Infinity;
    for(const [roleName,radius] of Object.entries(contacts)){
     const node=targetMap.get(roleName);
     if(node)lowest=Math.min(lowest,posedPosition(node)[1]-radius);
    }
    if(Number.isFinite(lowest))y=Math.max(-0.95,Math.min(0.25,0.035-lowest));
   }
   const localDelta=vec3.transformQuat(V(),[0,y,0],invHipParent);
   pos.set(vec3.add(V(),hipsLocal,localDelta),frame*3);
  }
  const animation=targetDoc.createAnimation(name);
  const input=targetDoc.createAccessor(name+'_time').setType('SCALAR').setArray(times).setBuffer(buffer);
  function track(n,kind,values,type){
   const output=targetDoc.createAccessor(name+'_'+n.getName()+'_'+kind).setType(type).setArray(values).setBuffer(buffer);
   const sample=targetDoc.createAnimationSampler().setInput(input).setOutput(output).setInterpolation('LINEAR');
   animation.addSampler(sample).addChannel(targetDoc.createAnimationChannel().setTargetNode(n).setTargetPath(kind).setSampler(sample));
  }
  for(const [node,values] of rotations)track(node,'rotation',values,'VEC4');
  const nativeIdle=root.listAnimations().find(a=>a.getName()==='idle');
  const idleRot=new Map((nativeIdle?.listChannels()??[]).filter(c=>c.getTargetPath()==='rotation').map(c=>[c.getTargetNode(),c.getSampler()]));
  for(const node of targetNodes){
   if(rotations.has(node))continue;
   const base=idleRot.get(node)?.getOutput()?.getElement(0,[])??node.getRotation();
   const values=new Float32Array(frames*4);
   for(let frame=0;frame<frames;frame++)values.set(base,frame*4);
   track(node,'rotation',values,'VEC4');
  }
  track(hipsT,'translation',pos,'VEC3');
  console.log('TRAVERSAL_IMPORTED',name,clip.getName(),pairs.length,'joints',duration);
  result.push({name,source:clip.getName().startsWith('CMU_')?'CMU / Bruce Hahne '+clip.getName():name==='vault'?'hhtools Parkour Mocap Apache-2.0':'Quaternius '+clip.getName(),tracks:pairs.length+1,duration});
 }
 const carry=root.listAnimations().find(a=>a.getName()==='carry');
 const idle=root.listAnimations().find(a=>a.getName()==='idle');
 if(carry&&idle){
  const clip=targetDoc.createAnimation('carry_idle');
  const armTracks=new Map(carry.listChannels().filter(c=>/clavicle|upperarm|forearm|hand/i.test(c.getTargetNode()?.getName()??'')).map(c=>[c.getTargetNode().getName()+':'+c.getTargetPath(),c]));
  const time=targetDoc.createAccessor('carry_hold_time').setType('SCALAR').setArray(new Float32Array([0,1])).setBuffer(buffer);
  for(const c of idle.listChannels()){
   const key=c.getTargetNode().getName()+':'+c.getTargetPath();
   const replacement=armTracks.get(key);
   let sample;
   if(replacement){
    const original=replacement.getSampler(),output=original.getOutput(),first=output.getElement(0,[]);
    const hold=targetDoc.createAccessor('carry_hold_'+key).setType(output.getType()).setArray(new Float32Array([...first,...first])).setBuffer(buffer);
    sample=targetDoc.createAnimationSampler().setInput(time).setOutput(hold).setInterpolation('LINEAR');
   }else{
    const old=c.getSampler(),output=old.getOutput(),first=output.getElement(0,[]);
    const hold=targetDoc.createAccessor('carry_stand_'+key).setType(output.getType()).setArray(new Float32Array([...first,...first])).setBuffer(buffer);
    sample=targetDoc.createAnimationSampler().setInput(time).setOutput(hold).setInterpolation('LINEAR');
   }
   clip.addSampler(sample).addChannel(targetDoc.createAnimationChannel().setTargetNode(c.getTargetNode()).setTargetPath(c.getTargetPath()).setSampler(sample));
  }
  result.push({name:'carry_idle',source:'Authored Rocketbox idle + Quaternius carry arm pose',tracks:clip.listChannels().length});
 }
 await writeFile('game/assets/TRAVERSAL-CREDITS.txt','Universal Animation Library 1 & 2, Quaternius / Gonzalo Furnier, CC0 1.0. Original Standard free packs: https://quaternius.com/packs/universalanimationlibrary.html and https://quaternius.com/packs/universalanimationlibrary2.html. Rest-pose retargeting and collision controller by Winterwood.\n');
 return result;
}
).test(norm(n.getName())));
    if(!bases.length)continue;
    const mean=V();for(const b of bases)vec3.add(mean,mean,b.getWorldTranslation());vec3.scale(mean,mean,1/bases.length);
    const restForward=vec3.normalize(V(),vec3.subtract(V(),mean,hand.getWorldTranslation()));
    const localForward=vec3.transformQuat(V(),restForward,inv(restT.get(hand)));
    const foreward=vec3.normalize(V(),vec3.subtract(V(),sourcePos(sh),sourcePos(sf)));
    let handDirection=finger?vec3.normalize(V(),vec3.subtract(V(),sourcePos(finger),sourcePos(sh))):foreward;
    if(vec3.length(handDirection)<0.8)handDirection=foreward;
    const isStrike=['punch','punch_cross','hook'].includes(name);
    if(isStrike&&vec3.dot(handDirection,foreward)<0.72)handDirection=vec3.normalize(V(),vec3.add(V(),vec3.scale(V(),foreward,0.85),vec3.scale(V(),handDirection,0.15)));
    const goal=vec3.normalize(V(),vec3.transformQuat(V(),handDirection,align));
    if(isStrike||name.startsWith('pistol_')){
     const neutral=mul(desired.get(fore),mul(inv(restT.get(fore)),restT.get(hand)));
     const pred=vec3.normalize(V(),vec3.transformQuat(V(),localForward,neutral));
     desired.set(hand,quat.normalize(Q(),mul(quat.rotationTo(Q(),pred,goal),neutral)));
    }
   }
   function targetWorld(n){if(!n)return Q();if(desired.has(n))return desired.get(n);return mul(targetWorld(getParent(n)),n.getRotation());}
   for(const [r,n] of pairs){
    let local=quat.normalize(Q(),mul(inv(targetWorld(getParent(n))),desired.get(n)));
    const a=rotations.get(n);
    if(frame&&quat.dot(local,a.subarray((frame-1)*4,frame*4))<0)local=quat.scale(Q(),local,-1);
    a.set(local,frame*4);
   }
   const h=sourcePos(hipsS);if(!firstHip)firstHip=vec3.clone(h);
   const base=name.startsWith('crouch')?srcRestHip:firstHip;
   let y=(h[1]-base[1])*scale;
   // World movement is collision driven. Keep only modest animated hip bob.
   if(name==='mantle'||name==='vault')y=0;
   y=Math.max(-0.55,Math.min(0.16,y));
   if(['roll','front_kick','roundhouse','pickup_ground'].includes(name)){
    const positions=new Map();
    function posedPosition(n){
     if(!n)return V();
     if(positions.has(n))return positions.get(n);
     const parent=getParent(n);
     const local=vec3.multiply(V(),n.getTranslation(),parent?.getWorldScale()??[1,1,1]);
     const p=vec3.add(V(),posedPosition(parent),vec3.transformQuat(V(),local,targetWorld(parent)));
     positions.set(n,p);return p;
    }
    const contacts=name==='roll'?{hips:0.12,spine1:0.14,spine2:0.14,spine3:0.15,head:0.105,lhand:0.045,rhand:0.045,lforearm:0.055,rforearm:0.055,lfoot:0.065,rfoot:0.065,ltoe:0.025,rtoe:0.025,lcalf:0.045,rcalf:0.045}:{lfoot:0.065,rfoot:0.065,ltoe:0.025,rtoe:0.025};
    let lowest=Infinity;
    for(const [roleName,radius] of Object.entries(contacts)){
     const node=targetMap.get(roleName);
     if(node)lowest=Math.min(lowest,posedPosition(node)[1]-radius);
    }
    if(Number.isFinite(lowest))y=Math.max(-0.95,Math.min(0.25,0.035-lowest));
   }
   const localDelta=vec3.transformQuat(V(),[0,y,0],invHipParent);
   pos.set(vec3.add(V(),hipsLocal,localDelta),frame*3);
  }
  const animation=targetDoc.createAnimation(name);
  const input=targetDoc.createAccessor(name+'_time').setType('SCALAR').setArray(times).setBuffer(buffer);
  function track(n,kind,values,type){
   const output=targetDoc.createAccessor(name+'_'+n.getName()+'_'+kind).setType(type).setArray(values).setBuffer(buffer);
   const sample=targetDoc.createAnimationSampler().setInput(input).setOutput(output).setInterpolation('LINEAR');
   animation.addSampler(sample).addChannel(targetDoc.createAnimationChannel().setTargetNode(n).setTargetPath(kind).setSampler(sample));
  }
  for(const [node,values] of rotations)track(node,'rotation',values,'VEC4');
  track(hipsT,'translation',pos,'VEC3');
  console.log('TRAVERSAL_IMPORTED',name,clip.getName(),pairs.length,'joints',duration);
  result.push({name,source:clip.getName().startsWith('CMU_')?'CMU / Bruce Hahne '+clip.getName():name==='vault'?'hhtools Parkour Mocap Apache-2.0':'Quaternius '+clip.getName(),tracks:pairs.length+1,duration});
 }
 const carry=root.listAnimations().find(a=>a.getName()==='carry');
 const idle=root.listAnimations().find(a=>a.getName()==='idle');
 if(carry&&idle){
  const clip=targetDoc.createAnimation('carry_idle');
  const armTracks=new Map(carry.listChannels().filter(c=>/clavicle|upperarm|forearm|hand/i.test(c.getTargetNode()?.getName()??'')).map(c=>[c.getTargetNode().getName()+':'+c.getTargetPath(),c]));
  const time=targetDoc.createAccessor('carry_hold_time').setType('SCALAR').setArray(new Float32Array([0,1])).setBuffer(buffer);
  for(const c of idle.listChannels()){
   const key=c.getTargetNode().getName()+':'+c.getTargetPath();
   const replacement=armTracks.get(key);
   let sample;
   if(replacement){
    const original=replacement.getSampler(),output=original.getOutput(),first=output.getElement(0,[]);
    const hold=targetDoc.createAccessor('carry_hold_'+key).setType(output.getType()).setArray(new Float32Array([...first,...first])).setBuffer(buffer);
    sample=targetDoc.createAnimationSampler().setInput(time).setOutput(hold).setInterpolation('LINEAR');
   }else{
    const old=c.getSampler(),output=old.getOutput(),first=output.getElement(0,[]);
    const hold=targetDoc.createAccessor('carry_stand_'+key).setType(output.getType()).setArray(new Float32Array([...first,...first])).setBuffer(buffer);
    sample=targetDoc.createAnimationSampler().setInput(time).setOutput(hold).setInterpolation('LINEAR');
   }
   clip.addSampler(sample).addChannel(targetDoc.createAnimationChannel().setTargetNode(c.getTargetNode()).setTargetPath(c.getTargetPath()).setSampler(sample));
  }
  result.push({name:'carry_idle',source:'Authored Rocketbox idle + Quaternius carry arm pose',tracks:clip.listChannels().length});
 }
 await writeFile('game/assets/TRAVERSAL-CREDITS.txt','Universal Animation Library 1 & 2, Quaternius / Gonzalo Furnier, CC0 1.0. Original Standard free packs: https://quaternius.com/packs/universalanimationlibrary.html and https://quaternius.com/packs/universalanimationlibrary2.html. Rest-pose retargeting and collision controller by Winterwood.\n');
 return result;
}
