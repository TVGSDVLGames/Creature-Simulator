import {mkdir,writeFile,readFile} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
const pin='0943055db6ec570bcef9f2c8b41c9e5467c808f9';
const base='https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/'+pin+'/';
async function getNative(get,url){
 const alternatives=[url,'https://cdn.jsdelivr.net/gh/microsoft/Microsoft-Rocketbox@'+pin+'/'+url.slice(base.length),'https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/'+pin+'/'+url.slice(base.length)+'?raw=1'];
 let last;
 for(const candidate of alternatives){try{const bytes=await get(candidate);if(bytes.length>5000)return bytes;}catch(e){last=e;console.warn('Native download retry',candidate,String(e));}}
 throw last??Error('Empty native animation');
}
export async function addNative(doc,io,get,gender){
 const prefix=gender==='female'?'f':'m';
 const name=gender==='female'?'Female_Adult_01':'Male_Adult_01';
 await mkdir('cache/native',{recursive:true});
 const ref='cache/native/'+name+'.fbx';
 await writeFile(ref,await readFile(ref).catch(()=>getNative(get,base+'Assets/Avatars/Adults/'+name+'/Export/'+name+'.fbx')));
 const root=doc.getRoot(),buffer=root.listBuffers()[0],map=new Map(root.listNodes().map(n=>[n.getName(),n]));
 const result=[];
 for(const [clip,id] of [['run','run_neutral_01'],['sprint','run_fast_01']]){
  const url=base+'Assets/Animations/all_animations_max_motextr_xy/'+prefix+'_'+id+'.max.fbx';
  const input='cache/native/'+clip+'.fbx',output='cache/native/'+clip+'.glb';
  await writeFile(input,await readFile(input).catch(()=>getNative(get,url)));
  execFileSync('python3',['convert_native.py','--','--input',input,'--rig',ref,'--name',clip,'--output',output,'--report','cache/native/'+clip+'.json'],{stdio:'inherit'});
  const src=await io.read(output);
  const original=src.getRoot().listAnimations()[0];
  if(!original)throw Error('Missing native action '+clip);
  const a=doc.createAnimation(clip);
  let count=0;
  const copied=new Map();
  function copy(acc){
   if(copied.has(acc))return copied.get(acc);
   const out=doc.createAccessor().setType(acc.getType()).setArray(acc.getArray().slice()).setNormalized(acc.getNormalized()).setBuffer(buffer);
   copied.set(acc,out);return out;
  }
  for(const ch of original.listChannels()){
   const n=map.get(ch.getTargetNode()?.getName()),kind=ch.getTargetPath();
   if(!n||!['translation','rotation'].includes(kind))continue;
   if(kind==='translation'&&!/pelvis/i.test(n.getName()))continue;
   const old=ch.getSampler();
   let output=copy(old.getOutput());
   if(kind==='translation'){
    const values=new Float32Array(old.getOutput().getArray());
    const x=values[0],z=values[2];
    for(let i=0;i<values.length;i+=3){values[i]=x;values[i+2]=z;}
    output=doc.createAccessor().setType('VEC3').setArray(values).setBuffer(buffer);
   }
   const sampler=doc.createAnimationSampler().setInput(copy(old.getInput())).setOutput(output).setInterpolation(old.getInterpolation());
   a.addSampler(sampler).addChannel(doc.createAnimationChannel().setTargetNode(n).setTargetPath(kind).setSampler(sampler));
   count++;
  }
  if(count<45)throw Error('Incomplete native run '+count);
  console.log('NATIVE_RUN_OK',clip,count);
  result.push({name:clip,tracks:count,source:url});
 }
 return result;
}
