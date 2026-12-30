'use strict';
// Limit previews to audio links supplied with an authenticated library result.
function summary(result,action,safe) {
  const objects=[result.structuredContent];
  for(const item of result.content||[]){
    if(item.type!=='text')continue;
    try{objects.push(JSON.parse(item.text))}catch{}
  }
  const tracks=new Map(),stats={},prices=[];
  const asText=x=>typeof x==='string'||typeof x==='number'?String(x):'';
  const number=x=>typeof x==='number'&&Number.isFinite(x) || typeof x==='string' && /^\d+(\.\d+)?$/.test(x);
  const norm=s=>String(s).replace(/[^a-z\d]/gi,'').toLowerCase();
  const prop=(obj,...keys)=>Object.entries(obj).find(([k])=>keys.includes(norm(k)))?.[1];
  const download=action==='audio-download';
  const isAudio=['library-list','library-search','audio-retrieve','audio-wait','audio-create','sounds-create','audio-extensions-create'].includes(action);
  function walk(x,path=[],depth=0){
    if(!x || typeof x!=='object'||depth>8)return;
    if(Array.isArray(x)){for(const v of x.slice(0,150))walk(v,path,depth+1);return}
    const direct=prop(x,'clipid','songid','audioid');
    const id=asText(direct??x.id);
    const title=asText(x.title??x.name);
    const stream=asText(prop(x,'audiourl','previewurl','streamurl','audiomp3url','mp3url'));
    const pathKey=path.at(-1)||'';
    if(isAudio && tracks.size<80 && id && id.length<150 && !tracks.has(id) &&
       !/(workspace|playlist|profile|user|job|task|artist)/.test(pathKey+' '+norm(x.type||x.kind||'')) &&
       (stream||direct||/^(clips?|songs?|audios?|audioclips?|tracks?)$/.test(pathKey)||(/^[a-f\d-]{36}$/i.test(id)&&title&&(x.status||x.duration||x.metadata?.duration||action.startsWith("library-"))))){
      const seconds=Number(x.duration??x.duration_seconds??x.metadata?.duration??0);
      tracks.set(id,{id,title:(title||'Untitled').slice(0,110),
         seconds:Number.isFinite(seconds)&&seconds>0&&seconds<1e7?seconds:0,
         stream:safe(stream,true)?stream:null,
         page:/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id)?'https://suno.com/song/'+id:null,
         status:asText(x.status).slice(0,50)});
    }
    for(const [key,v] of Object.entries(x)){
      let k=norm(key),trail=[...path,k];
      if(number(v)){
        if(action==='audio-costs' && prices.length<28 && (/cost|credit|price/.test(k)||trail.includes('costs')&&/sounds?|generate|create/.test(k))){
          let label=trail.join(' / ');
          if(!prices.some(item=>item.label===label))prices.push({label,amount:Number(v)});
        }
        if(action.startsWith('account-')||download){
          const dl=download||trail.some(s=>s.includes('download'));
          if(['creditsremaining','remainingcredits','availablecredits','creditsavailable','creditsleft','credits','creditsbalance','creditbalance','downloadcredits','downloadcreditsremaining','remainingdownloadcredits','downloadsremaining','numcredits','totalcreditsleft'].includes(k)
            || (k==='balance'&&path.length===0) || (['remaining','balance','available'].includes(k)&&path.some(s=>s.includes('credit')||s.includes('download')))){
            if(!trail.some(s=>/history|usageby|consumed|spent|costs|monthlylimit/.test(s))){
              const field=dl?'downloads':'balance';
              if(stats[field]===undefined || k.includes('remaining'))stats[field]=Number(v);
            }
          }
        }
      }
      if(typeof v==='object')walk(v,trail,depth+1)
    }
    if(download && (x.status==='requires_credit'||x.requires_credit===true))stats.requiresCredit=true;
  }
  for(const obj of objects)walk(obj);
  return {tracks:[...tracks.values()],stats,prices};
}
function selection(tool,r){
  if(!tool||!r||!Number.isFinite(r.bpm)||r.bpm<10||r.bpm>999||!Number.isFinite(r.beats)||r.beats<=0||
      !Number.isInteger(r.meter)||r.meter<1||r.meter>16||r.beats*60/r.bpm>900||typeof r.prompt!=='string'||!r.prompt.trim())throw Error('Check range and describe a loop first.');
  const payload={},str='Instrumental, '+r.bpm+' BPM, '+Number((r.beats/r.meter).toFixed(4))+' bars in '+r.meter+'/4. '+r.prompt.trim();
  let described=false;
  for(const f of tool.fields){
    const k=f.key.replaceAll('_','').toLowerCase();
    if(['description','prompt','text','prompttext','descriptiontext'].includes(k)&&!described){payload[f.key]=str;described=true}
    else if(['bpm','tempo','tempobpm'].includes(k))payload[f.key]=r.bpm;
    else if(['duration','durationseconds','durationsec','seconds','lengthseconds'].includes(k)){
      const duration=Number((r.beats*60/r.bpm).toFixed(f.kind==='integer'?0:4));
      if(!(duration>0))throw Error('This selection is shorter than the supported request duration.');
      payload[f.key]=duration;
    }
    else if(f.kind==='boolean'&&['loop','instrumental','isloop','makeinstrumental'].includes(k))payload[f.key]=true;
    else if(f.options?.includes('loop'))payload[f.key]='loop';
    else if(k==='idempotencykey')payload[f.key]=require('node:crypto').randomUUID();
    else if(k==='title')payload[f.key]='Barline '+r.bpm+' BPM';
    else if(f.required&&f.value)payload[f.key]=f.kind==='string'?f.value:JSON.parse(f.value)
  }
  if(!described)throw Error('Use the advanced form for this tool.');
  return payload;
}
module.exports={summary,selection};
