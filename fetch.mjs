import { refinePoses } from './pose_refine.mjs';
import { addNative } from './native.mjs';
import { addTraversal } from './traversal.mjs';
import { NodeIO } from '@gltf-transform/core';
import { dequantize } from '@gltf-transform/functions';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { MeshoptDecoder, MeshoptEncoder } from 'meshoptimizer';
import sharp from 'sharp';
import { mkdir, writeFile, readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { readdir } from 'node:fs/promises';
const BASE = 'https://ch-bas.github.io/rocketbox-threejs/';
const assets = 'game/assets';
await mkdir(assets,{recursive:true});
await mkdir('cache',{recursive:true});
await MeshoptDecoder.ready; await MeshoptEncoder.ready;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({'meshopt.decoder':MeshoptDecoder,'meshopt.encoder':MeshoptEncoder});
async function get(url){for(let n=0;n<3;n++){try{const r=await fetch(url,{signal:AbortSignal.timeout(120000)});if(!r.ok)throw Error('HTTP '+r.status+' '+url);return Buffer.from(await r.arrayBuffer());}catch(e){if(n===2)throw e;await new Promise(r=>setTimeout(r,2000));}}}
const hash = bytes=>createHash('sha256').update(bytes).digest('hex');
const index = JSON.parse(await get(BASE+'index.json'));
const release='https://github.com/ch-bas/rocketbox-threejs/releases/download/v0.3.0/rocketbox-threejs-high.zip';
const archive=await readFile('cache/high.zip').catch(()=>get(release));
await writeFile('cache/high.zip',archive);
execFileSync('unzip',['-q','-o','cache/high.zip','-d','cache/high']);
async function scan(dir){const all=[];for(const d of await readdir(dir,{withFileTypes:true})){const p=path.join(dir,d.name);if(d.isDirectory())all.push(...await scan(p));else all.push(p);}return all;}
const highFiles=await scan('cache/high');
const highIndexPath=highFiles.find(p=>path.basename(p)==='index.json');
if(!highIndexPath)throw Error('High quality pack missing manifest');
const highIndex=JSON.parse(await readFile(highIndexPath));
const checksums = new Map();
for(const a of [...(index.avatars??[]),...(highIndex.avatars??[])])for(const level of Object.values(a.levels??{}))if(level.file)checksums.set(level.file,level.sha256);
for(const a of index.animations?.files??[])checksums.set('animations/'+a.file,a.sha256);
async function retrieve(file){if(!checksums.get(file))throw Error('Not in source manifest: '+file);const local=highFiles.find(p=>path.basename(p)===path.basename(file));const data=local?await readFile(local):await get(BASE+file);if(hash(data)!==checksums.get(file))throw Error('Source hash mismatch '+file);const dest=path.join('cache',path.basename(file));await writeFile(dest,data);return {dest,data};}
const names=process.argv.slice(2).length?process.argv.slice(2):['Male_Adult_01'];
console.log('Selected',names);
const animations={};const manifest=[];
for(const gender of ['male','female']){
  const file='animations/rocketbox-anims-'+gender+'.glb';
  const source=await retrieve(file);
  animations[gender]=await io.read(source.dest);
}
for(const name of names){
 const gender=name.includes('Female')?'female':'male';
 const file=name+'.high.glb';
 const source=await retrieve(file);
 const doc=await io.read(source.dest);
 const root=doc.getRoot();
 // Remove compression extensions after decoding and restore broadly supported PNG.
 for(const texture of root.listTextures()){
  if(texture.getMimeType()==='image/webp'){
    texture.setImage(new Uint8Array(await sharp(texture.getImage()).png().toBuffer())).setMimeType('image/png');
  }
 }
 for(const extension of root.listExtensionsUsed())if(['EXT_meshopt_compression','EXT_texture_webp','KHR_mesh_quantization'].includes(extension.extensionName)&&extension.extensionName!=='KHR_mesh_quantization')extension.dispose();
 const src=animations[gender].getRoot();
 const byName=new Map(root.listNodes().map(n=>[n.getName(),n]));
 const buffer=root.listBuffers()[0]??doc.createBuffer();
 const copied=new Map();
 function accessor(a){
  if(copied.has(a))return copied.get(a);
  const out=doc.createAccessor(a.getName()).setType(a.getType()).setArray(a.getArray().slice()).setNormalized(a.getNormalized()).setBuffer(buffer);
  copied.set(a,out);return out;
 }
 let totalTracks=0;const clips=[];
 for(const original of src.listAnimations()){
  const anim=doc.createAnimation(original.getName());let count=0;
  for(const channel of original.listChannels()){
   const target=byName.get(channel.getTargetNode()?.getName());
   if(!target||!['translation','rotation','scale'].includes(channel.getTargetPath()))continue;
   const old=channel.getSampler();
   let output=accessor(old.getOutput());
   if(['walk','stroll','walk_start','walk_stop'].includes(original.getName()) && /pelvis/i.test(target.getName()) && channel.getTargetPath()==='translation'){
    const srcAccessor=old.getOutput();const raw=srcAccessor.getArray();const values=new Float32Array(raw.length);for(let k=0;k<srcAccessor.getCount();k++){const v=srcAccessor.getElement(k,[]);for(let j=0;j<3;j++)values[k*3+j]=v[j];}const x=values[0],z=values[2];
    for(let k=0;k<values.length;k+=3){values[k]=x;values[k+2]=z;}
    output=doc.createAccessor('InPlacePelvis').setType('VEC3').setArray(values).setBuffer(buffer);
   }
   const sampler=doc.createAnimationSampler().setInput(accessor(old.getInput())).setOutput(output).setInterpolation(old.getInterpolation());
   anim.addSampler(sampler);
   anim.addChannel(doc.createAnimationChannel().setTargetNode(target).setTargetPath(channel.getTargetPath()).setSampler(sampler));
   count++;
  }
  if(count<8)throw Error(name+' '+original.getName()+': too few matching tracks '+count);
  clips.push({name:original.getName(),tracks:count});totalTracks+=count;
 }
 if(clips.length<20||root.listSkins().length===0)throw Error('Incomplete character '+name);
 const extra=await addTraversal(doc,io,get);
 clips.push(...extra,...await addNative(doc,io,get,gender));
 // Authored pistol upper body on original walking locomotion. Retain source
 // leg keys and source aim keys; no generated walk cycle.
 const walk=root.listAnimations().find(a=>a.getName()==='walk');
 const aim=root.listAnimations().find(a=>a.getName()==='pistol_aim');
 if(walk&&aim){
  const a=doc.createAnimation('armed_walk');
  const upper=n=>/Spine|Clavicle|UpperArm|Forearm|Hand|Finger|Neck|Head/i.test(n?.getName()??'');
  for(const ch of walk.listChannels()){
   if(upper(ch.getTargetNode()))continue;
   const old=ch.getSampler();
   const smp=doc.createAnimationSampler().setInput(old.getInput()).setOutput(old.getOutput()).setInterpolation(old.getInterpolation());
   a.addSampler(smp).addChannel(doc.createAnimationChannel().setTargetNode(ch.getTargetNode()).setTargetPath(ch.getTargetPath()).setSampler(smp));
  }
  const duration=Math.max(...walk.listSamplers().map(s=>s.getInput().getMax([])[0]));
  const time=doc.createAccessor('armed_walk_time').setType('SCALAR').setArray(new Float32Array([0,duration])).setBuffer(buffer);
  for(const ch of aim.listChannels()){
   if(!upper(ch.getTargetNode()))continue;
   const src=ch.getSampler().getOutput(),v=src.getElement(Math.floor(src.getCount()/2),[]);
   const val=doc.createAccessor().setType(src.getType()).setArray(new Float32Array([...v,...v])).setBuffer(buffer);
   const smp=doc.createAnimationSampler().setInput(time).setOutput(val).setInterpolation('LINEAR');
   a.addSampler(smp).addChannel(doc.createAnimationChannel().setTargetNode(ch.getTargetNode()).setTargetPath(ch.getTargetPath()).setSampler(smp));
  }
  clips.push({name:'armed_walk',source:'Rocketbox walk + Quaternius Pistol Aim',tracks:a.listChannels().length});
 }
 clips.push(refinePoses(doc));
 const output=path.join(assets,name+'.glb');
 await doc.transform(dequantize());
 await io.write(output,doc);
 const bytes=await readFile(output);
 manifest.push({name,scene:'res://assets/'+name+'.glb',license:'MIT - Microsoft Rocketbox',source:release+'#'+file,source_sha256:hash(source.data),sha256:hash(bytes),clips});
 console.log('ROCKETBOX_READY',name,'clips',clips.length,'tracks',totalTracks,'bytes',bytes.length);
}
const license=await get('https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/master/LICENSE.md');
await writeFile(assets+'/LICENSE-ROCKETBOX.md',license);
await writeFile(assets+'/manifest.json',JSON.stringify(manifest,null,2));
