import {Document} from '@gltf-transform/core';
import {quat,vec3} from 'gl-matrix';
import {mkdir,readFile,writeFile} from 'node:fs/promises';
const pin='09a07f54f3bbb58797325f009282d0b2048a2871';
const root='https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/'+pin+'/';
const jobs=[
 ['CMU_Jab','data/014/14_01.bvh',258,334],
 ['CMU_Cross','data/013/13_17.bvh',2604,2676],
 ['CMU_Hook','data/014/14_03.bvh',1704,1752],
 ['CMU_Front_Kick','data/135/135_04.bvh',744,876],
 ['CMU_Roundhouse','data/135/135_11.bvh',816,972],
 ['CMU_Ground_Pickup','data/026/26_09.bvh',110,440]
];
async function cached(get,url,file){
 await mkdir('cache/mocap',{recursive:true});
 const bytes=await readFile(file).catch(()=>get(url));
 await writeFile(file,bytes);
 return bytes;
}
function parse(text){
 const [hierarchy,motion]=text.split(/\nMOTION\s*\n/);
 if(!motion)throw Error('BVH lacks motion');
 const tokens=hierarchy.match(/[{}]|[^\s{}]+/g);
 let cursor=1,channels=0;const nodes=[];
 function readNode(parent){
  const type=tokens[cursor++],name=tokens[cursor++];
  const n={name,parent,offset:[0,0,0],channels:[],start:0};
  if(tokens[cursor++]!=='{')throw Error('BVH hierarchy');
  if(type!=='End')nodes.push(n);
  while(tokens[cursor]!=='}'){
   const k=tokens[cursor];
   if(k==='OFFSET'){cursor++;n.offset=tokens.slice(cursor,cursor+3).map(Number);cursor+=3;}
   else if(k==='CHANNELS'){cursor++;const count=+tokens[cursor++];n.channels=tokens.slice(cursor,cursor+count);cursor+=count;n.start=channels;channels+=count;}
   else if(k==='JOINT'||k==='End')readNode(n);
   else throw Error('Unknown BVH '+k);
  }
  cursor++;return n;
 }
 readNode(null);
 const lines=motion.trim().split('\n');
 const rows=lines.slice(2).map(l=>l.trim().split(/\s+/).map(Number));
 if(rows.some(r=>r.length!==channels))throw Error('Invalid BVH row');
 return {nodes,rows,dt:Number(lines[1].split(':')[1])};
}
function sample(n,row){
 const q=quat.create(),pos=vec3.clone(n.offset);
 for(let i=0;i<n.channels.length;i++){
  const type=n.channels[i],v=row[n.start+i],axis='XYZ'.indexOf(type[0]);
  if(type.endsWith('position'))pos[axis]+=v;
  else if(type.endsWith('rotation')){
   const direction=[0,0,0];direction[axis]=1;
   quat.multiply(q,q,quat.setAxisAngle(quat.create(),direction,v*Math.PI/180));
  }
 }
 return {q,pos};
}
function toDocument(text,name,first,last){
 const {nodes,rows,dt}=parse(text);
 if(last>=rows.length||first<1)throw Error('Invalid trim '+name);
 const doc=new Document(),buf=doc.createBuffer(),scene=doc.createScene('Motion');
 const map=new Map(),firstRoot=sample(nodes[0],rows[first]);
 const scale=0.93/Math.abs(firstRoot.pos[1]);
 const renames={LowerBack:'Spine001',Spine:'Spine002',Spine1:'Spine003',Neck:'NeckAux',Neck1:'Neck'};
 const fwd=vec3.transformQuat(vec3.create(),[0,0,1],firstRoot.q);
 const yaw=Math.atan2(fwd[0],fwd[2]);
 const align=quat.setAxisAngle(quat.create(),[0,1,0],-yaw);
 for(const n of nodes){
  const rest=sample(n,rows[0]);
  const out=doc.createNode(renames[n.name]??n.name).setRotation(rest.q).setTranslation(n.parent?vec3.scale(vec3.create(),n.offset,scale):[0,0.93,0]);
  map.set(n,out);
  if(n.parent)map.get(n.parent).addChild(out);else scene.addChild(out);
 }
 const stride=2;
 const count=Math.floor((last-first)/stride)+1;
 const times=new Float32Array(count),data=new Map(nodes.map(n=>[n,new Float32Array(count*4)])),hips=new Float32Array(count*3);
 for(let i=0;i<count;i++){
  const frame=first+i*stride;
  times[i]=(frame-first)*dt;
  for(const n of nodes){
   const v=sample(n,rows[frame]);let q=v.q;
   if(!n.parent){
    q=quat.multiply(quat.create(),align,q);
    const travel=vec3.fromValues(v.pos[0]-firstRoot.pos[0],v.pos[1],v.pos[2]-firstRoot.pos[2]);
    vec3.transformQuat(travel,travel,align);vec3.scale(travel,travel,scale);
    hips.set(travel,i*3);
   }
   const a=data.get(n);
   if(i&&quat.dot(q,a.subarray((i-1)*4,i*4))<0)quat.scale(q,q,-1);
   a.set(q,i*4);
  }
 }
 const animation=doc.createAnimation(name);
 const input=doc.createAccessor().setType('SCALAR').setArray(times).setBuffer(buf);
 function track(node,kind,values,type){
  const output=doc.createAccessor().setType(type).setArray(values).setBuffer(buf);
  const sampler=doc.createAnimationSampler().setInput(input).setOutput(output).setInterpolation('LINEAR');
  animation.addSampler(sampler).addChannel(doc.createAnimationChannel().setTargetNode(node).setTargetPath(kind).setSampler(sampler));
 }
 for(const [n,a] of data)track(map.get(n),'rotation',a,'VEC4');
 track(map.get(nodes[0]),'translation',hips,'VEC3');
 console.log('CMU_MOCAP_READY',name,first,last,count,dt,scale);
 return doc;
}
export async function loadMocap(io,get){
 const docs=[];
 for(const [name,file,first,last] of jobs){
  let bytes;
  try{bytes=await cached(get,root+file,'cache/mocap/'+file.split('/').pop());}
  catch(e){bytes=await cached(get,'https://cdn.jsdelivr.net/gh/una-dinosauria/cmu-mocap@'+pin+'/'+file,'cache/mocap/'+file.split('/').pop());}
  docs.push(toDocument(bytes.toString('utf8'),name,first,last));
 }
 await writeFile('game/assets/CMU-CREDITS.txt','Original Carnegie Mellon University Graphics Lab Motion Capture Database (https://mocap.cs.cmu.edu/), BVH conversion by Bruce Hahne, repository https://github.com/una-dinosauria/cmu-mocap at '+pin+'. Trials 14_01, 13_17, 14_03 (boxing), 135_04 (front kick), 135_11 (side kick), and 26_09 (pickup). The data is licensed for use in commercial products, not for separate resale. Original READMEFIRST follows.\n\n'+(await get(root+'READMEFIRST.txt')).toString('utf8'));
 // A genuine hand-supported vault, independent of the ordinary jump and mantle.
 const id='box-vault-mid-021',source='https://huggingface.co/datasets/rxr1/parkour-mocap-glb';
 try{
  const directory='motion/'+id;
  const entries=JSON.parse((await get('https://huggingface.co/api/datasets/rxr1/parkour-mocap-glb/tree/main/'+directory)).toString('utf8'));
  const item=entries.find(e=>e.path.endsWith('.glb'));
  if(!item)throw Error('Vault asset not found');
  const local='cache/mocap/vault.glb';
  await cached(get,source+'/resolve/main/'+item.path+'?download=true',local);
  const d=await io.read(local),clip=d.getRoot().listAnimations()[0];
  if(!clip)throw Error('No original vault motion');
  clip.setName('Parkour_Vault');
  docs.push(d);
  console.log('PARKOUR_VAULT_SOURCE',item.path,d.getRoot().listNodes().map(n=>n.getName()).slice(0,30).join(','));
  await writeFile('game/assets/VAULT-CREDITS.txt','hhtools Parkour Mocap by YaojieShen and human-humanoid-tools contributors (Roboparty), Apache-2.0. Source https://huggingface.co/datasets/YaojieShen/hhtools_parkour_mocap. Retargeted source distribution '+source+'; original '+item.path+'. Quaternius Universal Base Characters CC0. Motion trimmed and retargeted to Rocketbox.\n\n'+(await get('https://www.apache.org/licenses/LICENSE-2.0.txt')).toString('utf8'));
 }catch(e){console.warn('Optional vault source unavailable',String(e));}
 return docs;
}
