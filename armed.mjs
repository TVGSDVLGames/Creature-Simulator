export function composeArmed(doc){
 const root=doc.getRoot(),buf=root.listBuffers()[0],result=[];
 const aim=root.listAnimations().find(a=>a.getName()==='weapon_aim');
 if(!aim)throw Error('Missing authored aim clip');
 const upper=/spine|neck|head|clavicle|upperarm|forearm|hand|finger|thumb/i;
 const aims=new Map(aim.listChannels().filter(c=>upper.test(c.getTargetNode().getName())&&c.getTargetPath()==='rotation').map(c=>[c.getTargetNode(),c]));
 for(const [name,source] of [['weapon_walk','walk'],['weapon_run','run']]){
  const walk=root.listAnimations().find(a=>a.getName()===source);
  const animation=doc.createAnimation(name);
  const length=Math.max(...walk.listSamplers().map(s=>s.getInput().getMax([])[0]));
  const t=doc.createAccessor(name+'_upper_time').setType('SCALAR').setArray(new Float32Array([0,length])).setBuffer(buf);
  for(const c of walk.listChannels()){
   if(aims.has(c.getTargetNode())&&c.getTargetPath()==='rotation')continue;
   animation.addSampler(c.getSampler()).addChannel(doc.createAnimationChannel().setTargetNode(c.getTargetNode()).setTargetPath(c.getTargetPath()).setSampler(c.getSampler()));
  }
  for(const [node,c] of aims){
   const data=c.getSampler().getOutput(),q=data.getElement(Math.floor(data.getCount()/2),[]);
   const out=doc.createAccessor(name+'_'+node.getName()).setType('VEC4').setArray(new Float32Array([...q,...q])).setBuffer(buf);
   const samp=doc.createAnimationSampler().setInput(t).setOutput(out).setInterpolation('LINEAR');
   animation.addSampler(samp).addChannel(doc.createAnimationChannel().setTargetNode(node).setTargetPath('rotation').setSampler(samp));
  }
  result.push({name,source:'Layered original Rocketbox '+source+' and Quaternius pistol aim',tracks:animation.listChannels().length});
 }
 return result;
}
