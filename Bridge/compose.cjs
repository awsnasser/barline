'use strict';
// The connector maps a plain prompt to fields actually offered by this session.
// Creating the review is local. The only write is an explicitly approved ticket.
const {randomUUID}=require('node:crypto');
const normal=k=>String(k).toLowerCase().replace(/[^a-z0-9]/g,'');
const action=t=>t.name.toLowerCase().replace(/[_.]/g,'-').replace(/^suno-/,'');
const soundKinds={loop:['loop','seamlessloop'],shot:['oneshot','single','sample','sfx','soundeffect','shot']};
const labels={loop:'Loop',shot:'One-shot',song:'Song'};
const valueFor=(f,names)=>f.options?.find(v=>names.includes(normal(v)));
function compose(offered,r){
  const kind=r?.kind;
  if(!Object.hasOwn(labels,kind))throw Error('Choose a sound type.');
  const text=typeof r.prompt==='string'?r.prompt.trim():'';
  if(!text)throw Error('Describe what you want to hear.');
  const song=kind==='song',loop=kind==='loop',cue=r.follow!==false;
  const tool=offered.find(t=>action(t)===(song?'audio-create':'sounds-create'));
  if(!tool)throw Error(labels[kind]+' creation is unavailable in this session. Check the available actions.');
  const fields=tool.fields, input=JSON.parse(tool.schema||'{}').properties||{};
  const instrumental=song?r.instrumental!==false:true;
  const byKey=(...keys)=>keys.map(k=>fields.find(f=>normal(f.key)===k)).find(Boolean);
  const desc=song?byKey('gptdescriptionprompt','descriptionprompt','prompt','description','prompttext','text','styleprompt','style','tags'):byKey('description','prompt','text','prompttext','descriptiontext','sounddescription');
  const advanced='Open Advanced actions to set the extra fields for this account.';
  if(!desc||!['string','json'].includes(desc.kind))throw Error(advanced);
  let grid='';
  if(cue){
    if(!Number.isFinite(r.bpm)||r.bpm<10||r.bpm>999||!Number.isFinite(r.beats)||r.beats<=0||!Number.isInteger(r.meter)||r.meter<1||r.meter>16||r.beats*60/r.bpm>900)throw Error('Check the FL selection or turn off Use FL timing.');
    grid=r.bpm+' BPM'+(kind==='shot'?'':', '+Number((r.beats/r.meter).toFixed(4))+' bars in '+r.meter+'/4');
  }
  const words=[loop?'Seamless instrumental loop':kind==='shot'?'Single one-shot, no loop':instrumental?'Instrumental song':'Song with vocals',grid].filter(Boolean).join(', ')+'. '+text;
  const args={[desc.key]:words};
  const schema=f=>{
    const spec=input[f.key]||{};
    return {...spec,...((spec.anyOf||spec.oneOf||[]).find(x=>x.type===f.kind)||{})};
  };
  for(const f of fields){
    const k=normal(f.key);
    if(f===desc)continue;
    if(k==='idempotencykey')args[f.key]=randomUUID();
    else if(cue&&['tempo','bpm','tempobpm'].includes(k))args[f.key]=f.kind==='string'?String(r.bpm):r.bpm;
    else if(cue&&(loop||song)&&['duration','durationseconds','durationsec','seconds','lengthseconds'].includes(k)){
      const n=Number((r.beats*60/r.bpm).toFixed(f.kind==='integer'?0:4));
      if(!(n>0))throw Error('Choose a longer range.');
      args[f.key]=f.kind==='string'?String(n):n;
    }
    else if(f.kind==='boolean'&&['instrumental','isinstrumental','makeinstrumental','instrumentalonly'].includes(k))args[f.key]=instrumental;
    else if(!song&&['loop','isloop','looping','makeloop'].includes(k)&&f.kind==='boolean')args[f.key]=loop;
    else if(['custom','custommode','iscustom'].includes(k)&&f.kind==='boolean')args[f.key]=false;
    else if(['type','mode','soundtype','soundmode','generationmode','cliptype','audiotype'].includes(k)){
      const choice=valueFor(f,song?['simple','music','song','description']:soundKinds[kind]);
      if(choice!==undefined)args[f.key]=choice;
      else if(!song&&f.options?.some(x=>[...soundKinds.loop,...soundKinds.shot].includes(normal(x))))throw Error('This sound type is unavailable. Choose another mode.');
      else if(!song&&!f.options?.length&&['soundtype','type'].includes(k))args[f.key]=loop?'loop':'one_shot';
    }
    else if(k==='title'&&f.required)args[f.key]='Barline '+labels[kind];
    if(args[f.key]===undefined&&f.required&&f.value!==''){
      try{args[f.key]=f.kind==='string'?f.value:JSON.parse(f.value)}catch{}
    }
  }
  for(const f of fields){
    const v=args[f.key],spec=schema(f);
    if(v===undefined){
      if(f.required)throw Error('Missing '+f.key+'. '+advanced);
      continue;
    }
    if(f.options.length&&!f.options.includes(String(v)))throw Error('Unsupported '+f.key+'. '+advanced);
    if(f.kind==='integer'&&!Number.isInteger(v))throw Error('Use a whole number for '+f.key+'.');
    if(typeof v==='number'&&(v<spec.minimum||v>spec.maximum||v<=spec.exclusiveMinimum||v>=spec.exclusiveMaximum))
      throw Error('Adjust '+f.key+' to fit the available range or turn off Use FL timing.');
    if(typeof v==='string'&&[...v].length>spec.maxLength)throw Error('Shorten '+f.key+' to '+spec.maxLength+' characters or fewer, including timing.');
    if(typeof v==='string'&&[...v].length<spec.minLength)throw Error('Add more detail to '+f.key+'.');
  }
  const detail=Object.entries(args).filter(([k])=>k!==desc.key&&normal(k)!=='idempotencykey').map(([k,v])=>{
    let name=k.replace(/([a-z])([A-Z])/g,'$1 $2').replaceAll('_',' ');
    name=normal(k)==='bpm'?'BPM':name.charAt(0).toUpperCase()+name.slice(1).toLowerCase();
    const value=typeof v==='object'?JSON.stringify(v):typeof v==='boolean'?(v?'Yes':'No'):String(v);
    return name+'   '+value;
  });
  return {tool,args,kind,review:[words,...(detail.length?['',...detail]:[])].join('\n')};
}
// Status lookups use identifiers from this generation only. Never send a
// generation, task or user ID to a download action.
function progress(result,prior){
  const next={clips:[],jobs:[],generations:[],tasks:[]};
  const add=(group,s)=>{if(typeof s==='string'&&s.trim()&&s.length<=150&&!group.includes(s)&&group.length<12)group.push(s)};
  for(const t of result.tracks||[])add(next.clips,t.id);
  for(const id of result.ids||[])if(id.downloadable)add(next.clips,id.value);
  function walk(x,depth=0,parent=''){
    if(!x||typeof x!=='object'||depth>7)return;
    if(Array.isArray(x)){for(const y of x.slice(0,30))walk(y,depth+1,parent);return}
    for(const [k,v]of Object.entries(x)){
      let key=normal(k);
      if(key==='id')key=normal(x.type||x.kind||parent).replace(/s$/,'')+'id';
      let group=/^(clip|song|audio)ids?$/.test(key)?next.clips:/^jobids?$/.test(key)?next.jobs:/^taskids?$/.test(key)?next.tasks:/^generationids?$/.test(key)?next.generations:null;
      if(group)for(const id of [].concat(v).slice(0,12))add(group,id);
      if(v&&typeof v==='object')walk(v,depth+1,k);
    }
  }
  walk(result.structuredContent);
  for(const i of result.content||[]){try{walk(JSON.parse(i.text))}catch{}}
  if(prior)for(const k in next)if(!next[k].length)next[k]=prior[k];
  return next;
}
function lookup(offered,ids){
  if(!ids)return null;
  for(const code of ['audio-retrieve','audio-wait']){
    const tool=offered.find(t=>action(t)===code);
    if(!tool)continue;
    const candidates=[];
    for(const f of tool.fields){
      const key=normal(f.key),array=f.kind==='array',base=key.replace(/s$/,'');
      const values=['clipid','songid','audioid','id'].includes(base)?ids.clips:base==='jobid'?ids.jobs:base==='generationid'?ids.generations:base==='taskid'?ids.tasks:null;
      if(values?.length)candidates.push({f,array,values});
    }
    candidates.sort((a,b)=>Number(b.f.required)-Number(a.f.required)||Number(b.array)-Number(a.array));
    const best=candidates[0];
    if(!best||tool.fields.some(f=>f.required&&f!==best.f&&!f.value))continue;
    const requests=best.array?[best.values]:best.values;
    return {tool,requests:requests.map(v=>({[best.f.key]:v}))};
  }
  return null;
}
function createFlow(){
  let staged=null,ids=null;
  function prepare(offered,range){
    staged=null;
    const d=compose(offered,range);
    staged={...d,key:randomUUID(),expiry:Date.now()+300000};
    return {ticket:staged.key,review:d.review,kind:d.kind};
  }
  function take(req){
    if(!staged||req.confirmed!==true||req.ticket!==staged.key||Date.now()>staged.expiry)throw Error('Review the prompt again before generating.');
    const d=staged;staged=null;ids=null;
    return {tool:d.tool,args:d.args};
  }
  function cancel(req){if(req.ticket===staged?.key)staged=null}
  function record(result,details,offered,update){
    ids=progress({...result,...details},update?ids:null);
    const final=(details.tracks||[]).every(t=>t.stream||/^(complete|completed|done|ready|failed|error|cancelled)$/i.test(t.status));
    const ok=details.tracks?.length&&final&&ids.clips.every(id=>details.tracks.some(t=>t.id===id));
    if(ok||(!update&&details.failed))ids=null;
    return !!lookup(offered,ids);
  }
  return {prepare,take,cancel,record,check:offered=>lookup(offered,ids)};
}
module.exports={compose,createFlow,progress,lookup};
