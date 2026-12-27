import {quat,vec3} from 'gl-matrix';
const Q=()=>quat.create(),V=()=>vec3.create();
const norm=n=>n.toLowerCase().replace(/[^a-z0-9]/g,'');
const strikes=['punch','punch_cross','hook','front_kick','roundhouse'],armed=['pistol_idle','pistol_aim','pistol_fire','pistol_reload','armed_walk'];
const mul=(a,b)=>quat.multiply(Q(),a,b),inv=a=>quat.invert(Q(),a);
function sample(s,t){
 const times=s.getInput().getArray(),out=s.getOutput();let i=0;
 while(i+1<times.length&&times[i+1]<t)i++;
 const j=Math.min(i+1,times.length-1),u=j===i?0:Math.max(0,Math.min(1,(t-times[i])/(times[j]-times[i])));
 return quat.normalize(Q(),quat.slerp(Q(),out.getElement(i,[]),out.getElement(j,[]),u));
}
export function refinePoses(doc){
 const root=doc.getRoot(),buffer=root.listBuffers()[0],joints=root.listSkins()[0].listJoints(),nodes=new Map(joints.map(n=>[norm(n.getName()),n]));
 const anims=new Map(root.listAnimations().map(a=>[a.getName(),a]));
 const nativeClips=['knock_door','drink','phone_talk','work_table','talk','idle','wave','run','sprint'].map(n=>anims.get(n)).filter(Boolean),fists=new Map(),grips=new Map();
 for(const side of ['l','r']){
  const digits=[];
  for(let d=1;d<=4;d++){const chain=['','1','2'].map(x=>nodes.get('bip01'+side+'finger'+d+x)).filter(Boolean);if(chain.length>=2)digits.push(chain);}
  if(digits.length<3)throw Error('Missing finger chains '+side);
  const fingerNodes=digits.flat();
  let best=-1,bestPose,bestSource='';
  for(const clip of nativeClips){
   const duration=Math.max(...clip.listSamplers().map(s=>s.getInput().getMax([])[0]));
   const tracks=new Map(clip.listChannels().filter(c=>c.getTargetPath()==='rotation'&&/finger/i.test(c.getTargetNode().getName())).map(c=>[c.getTargetNode(),c.getSampler()]));
   for(let t=0;t<=duration;t+=0.10){
    const p=new Map([...tracks].map(([n,s])=>[n,sample(s,t)]));
    let score=0,count=0;
    for(const node of fingerNodes){if(!p.has(node))continue;const q=mul(inv(node.getRotation()),p.get(node));score+=2*Math.acos(Math.min(1,Math.abs(q[3])));count++;}
    if(count>=8&&score/count>best){best=score/count;bestPose=p;bestSource=clip.getName()+' @ '+t.toFixed(2);}
   }
  }
  if(!bestPose)throw Error('No native finger samples '+side);
  for(const chain of digits){
   for(let i=0;i<chain.length;i++){
    const n=chain[i],r=n.getRotation(),native=bestPose.get(n)??r;
    const delta=quat.normalize(Q(),mul(inv(r),native));if(delta[3]<0)quat.scale(delta,delta,-1);
    let angle=2*Math.acos(Math.min(1,delta[3])),axis=vec3.fromValues(delta[0],delta[1],delta[2]);
    if(angle<0.12||vec3.length(axis)<0.001){
     const across=vec3.subtract(V(),digits[0][0].getWorldTranslation(),digits.at(-1)[0].getWorldTranslation());
     axis=vec3.transformQuat(V(),vec3.normalize(V(),across),inv(n.getWorldRotation()));
     const neighbor=fingerNodes.find(j=>bestPose.has(j)&&quat.getAngle(j.getRotation(),bestPose.get(j))>0.35);
     if(neighbor){const nd=mul(inv(neighbor.getRotation()),bestPose.get(neighbor));const world=vec3.transformQuat(V(),[nd[0],nd[1],nd[2]],neighbor.getWorldRotation());const local=vec3.transformQuat(V(),world,inv(n.getWorldRotation()));if(vec3.dot(axis,local)<0)vec3.negate(axis,axis);}
     else if(side==='l')vec3.negate(axis,axis);
    }
    vec3.normalize(axis,axis);
    const correction=quat.setAxisAngle(Q(),axis,Math.max([0.94,1.17,0.72][i],Math.min(angle,1.35)));
    fists.set(n,mul(r,correction));
    grips.set(n,bestPose.get(n)??r);
   }
  }
  for(const n of joints.filter(n=>norm(n.getName()).startsWith('bip01'+side+'finger0'))){fists.set(n,bestPose.get(n)??n.getRotation());grips.set(n,bestPose.get(n)??n.getRotation());}
  console.log('HAND_POSE_SOURCE',side,bestSource,'native flex',best);
 }
 function putConstant(clip,n,q,duration){
  const old=clip.listChannels().find(c=>c.getTargetNode()===n&&c.getTargetPath()==='rotation');
  if(old){const sampler=old.getSampler();clip.removeChannel(old);old.dispose();if(!clip.listChannels().some(c=>c.getSampler()===sampler)){clip.removeSampler(sampler);sampler.dispose();}}
  const time=doc.createAccessor().setType('SCALAR').setArray(new Float32Array([0,duration])).setBuffer(buffer);
  const output=doc.createAccessor().setType('VEC4').setArray(new Float32Array([...q,...q])).setBuffer(buffer);
  const sampler=doc.createAnimationSampler().setInput(time).setOutput(output).setInterpolation('LINEAR');
  clip.addSampler(sampler).addChannel(doc.createAnimationChannel().setTargetNode(n).setTargetPath('rotation').setSampler(sampler));
 }
 for(const name of [...strikes,...armed]){
  const clip=anims.get(name);if(!clip)throw Error('Missing pose '+name);
  const duration=Math.max(...clip.listSamplers().map(s=>s.getInput().getMax([])[0]));
  if(strikes.includes(name))for(const c of clip.listChannels()){
   if(c.getTargetPath()!=='rotation'||/finger/i.test(c.getTargetNode().getName()))continue;
   const s=c.getSampler(),old=s.getOutput(),count=old.getCount();if(count<5)continue;
   const values=new Float32Array(count*4);
   for(let i=0;i<count;i++){
    const mid=old.getElement(i,[]),a=old.getElement(Math.max(0,i-1),[]),b=old.getElement(Math.min(count-1,i+1),[]);
    values.set(quat.normalize(Q(),quat.slerp(Q(),mid,quat.slerp(Q(),a,b,0.5),0.18)),i*4);
   }
   s.setOutput(doc.createAccessor().setType('VEC4').setArray(values).setBuffer(buffer));
  }
  for(const [n,fist] of fists){
   const q=armed.includes(name)?(grips.get(n)??fist):fist;
   putConstant(clip,n,q,duration);
  }
  console.log('POSE_REFINED',name,fists.size);
 }
 const jab=anims.get('punch'),guard=doc.createAnimation('combat_guard');
 for(const c of jab.listChannels()){
  const out=c.getSampler().getOutput(),value=out.getElement(0,[]);
  const time=doc.createAccessor().setType('SCALAR').setArray(new Float32Array([0,1])).setBuffer(buffer);
  const v=doc.createAccessor().setType(out.getType()).setArray(new Float32Array([...value,...value])).setBuffer(buffer);
  const sampler=doc.createAnimationSampler().setInput(time).setOutput(v).setInterpolation('LINEAR');
  guard.addSampler(sampler).addChannel(doc.createAnimationChannel().setTargetNode(c.getTargetNode()).setTargetPath(c.getTargetPath()).setSampler(sampler));
 }
 return {name:'combat_guard',tracks:guard.listChannels().length,source:'Captured boxing guard with native hand pose correction'};
}
