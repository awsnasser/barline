/* Barline. Pure timing and project code shared by the Mac and Windows builds.
   The blank project is read from the local FL Studio installation at runtime. */
'use strict';
var BarlineEngine = (() => {
  const clamp=(v,l,h)=>Math.min(h,Math.max(l,v));
  const median=a=>a.slice().sort((l,r)=>l-r)[Math.floor(a.length/2)];
  function analyse({events,seconds,bpm,beats,meter,rate,liveStart=false}) {
    if(![seconds,bpm,beats,meter,rate].every(v=>Number.isFinite(v)&&v>0))throw Error('Check BPM, bars and source length.');
    const peak=events.reduce((a,e)=>Math.max(a,e[1]),0);
    if(!peak || events.length<4) throw Error('Too few clear attacks. Choose a drum stem or set Source In manually.');
    const points=events.filter(e=>e[1]>=peak*.11).map(e=>[e[0]/rate,Math.sqrt(e[1]/peak)]);
    if(points.length<4)throw Error('Choose a reference with at least four clear attacks.');
    // Pairwise beat intervals tolerate skipped hits and syncopation. A sparse sample
    // of pairs bounds the cost for long, very busy percussion stems.
    const gaps=[];
    for(let i=0;i<points.length;i+=Math.max(1,Math.ceil(points.length/280))) {
      let [x,a]=points[i];
      for(let j=i+1;j<points.length&&j<i+42;j++){
        const d=points[j][0]-x;if(d>4.2)break;
        if(d>.276)gaps.push([d,a*points[j][1]]);
      }
    }
    if(gaps.length<3)throw Error('No stable pulse found. Use manual timing.');
    function score(b){
      const step=60/b;let sum=0;
      for(const [d,w] of gaps){
        let k=Math.round(d/step); if(k<1 || k>9)continue;
        let dev=(d-k*step)/(.015+.0018*k);
        if(Math.abs(dev)<3)sum+=w*(k===1?1.28:1)/(1+.12*k)*Math.exp(-dev*dev/2);
      }
      return sum*(1+.09*Math.exp(-Math.abs(b-bpm)/9))*(b>155?.96:1);
    }
    let best=0,tempo=0;
    for(let b=60;b<=200;b+=.5){const s=score(b);if(s>best){best=s;tempo=b}}
    if(!tempo)throw Error('Set Source In manually. No beat matched.');
    const base=tempo;
    for(let i=-24;i<=24;i++){let b=base+i*.02,s=score(b);if(s>best){best=s;tempo=b}}
    let beat=60/tempo;
    let anchor=points[0][0], top=-1;
    const early=points.filter(([t])=>t<points[0][0]+.86*beat);
    for(const [t,w] of early){
      let total=0;
      for(const [s,k] of points){
        if(s>t+beat*16)break;
        const j=Math.round((s-t)/beat), err=(s-t-j*beat)/.031;
        total+=k*Math.exp(-err*err/2)*(j%meter===0?1.32:1);
      }
      total*=.78+.22*w;
      if(total>top){top=total;anchor=t}
    }
    // A groove can accelerate for several beats and return to tempo. Compare the
    // short-interval estimate with the phase of attacks across the entire file.
    function agreement(b){
      const step=60/b;
      let sum=0;
      for(let i=0;i<points.length;i+=Math.max(1,Math.ceil(points.length/1200))){
        let [t,w]=points[i],offset=t-anchor;
        const err=(offset-Math.round(offset/step)*step)/.047;
        sum+=w/(1+err*err);
      }
      return sum;
    }
    let initial=tempo, winner=agreement(tempo);
    const fullLength=60*beats/(seconds-anchor);
    if(points.length>=8){
      for(let j=-180;j<=180;j++){
        const candidate=initial+j*.025;
        if(candidate<60||candidate>200)continue;
        let v=agreement(candidate);
        if(v>winner){winner=v;tempo=candidate}
      }
      // Prefer the export boundary if the attacks support that interpretation.
      if(Math.abs(fullLength-initial)<4.5&&agreement(fullLength)>.88*winner)tempo=fullLength;
    }
    // Dense syncopation can favour a subdivision. Compare one vote per beat
    // across the whole file before accepting a very different bar count.
    function support(b,origin){
      const step=60/b,votes=new Map();
      for(const [t,w] of points){
        const k=Math.round((t-origin)/step),err=t-origin-k*step;
        if(k<0||Math.abs(err)>.05)continue;
        const value=(.62+.38*w)*Math.exp(-.5*(err/.033)**2);
        votes.set(k,Math.max(value,votes.get(k)||0));
      }
      return [...votes.values()].reduce((acc,n)=>acc+n,0)/Math.max(1,Math.round((seconds-origin)/step));
    }
    let resolved=false;
    const first=liveStart&&points[0][0]<.024?0:points[0][0];
    if(beats>=8&&Math.abs(seconds-first-beats*60/bpm)<.52*60/bpm &&
       Math.abs(tempo-bpm)/bpm>.08){
      const nominal=support(bpm,first),alt=support(tempo,anchor);
      if(nominal>=.44&&nominal>=.83*alt){
        anchor=first;tempo=bpm;resolved=true;
      }
    }
    if(liveStart&&anchor<.024)anchor=0;
    beat=60/tempo;
    // Adjust the tempo using late beats only when they agree with the early grid.
    const matches=new Map();
    for(const [t,w] of points){
      let i=Math.round((t-anchor)/beat), err=t-anchor-i*beat;
      if(i<0||Math.abs(err)>.102)continue;
      let value=w*(1-.65*Math.abs(err)/.102);
      if(!matches.has(i)||matches.get(i).value<value)matches.set(i,{t,w,value,err});
    }
    const span=Math.max(1,Math.round((seconds-anchor)/beat));
    let sumxx=0,sumxy=0,errors=[];
    for(const [i,e] of matches){
      if(Math.abs(e.err)<.058){sumxx+=i*i*e.w;sumxy+=i*(e.t-anchor)*e.w}
      errors.push(Math.abs(e.err));
    }
    if(!resolved && Math.abs(tempo-fullLength)>.001 && sumxx>1 && sumxy>0 && Math.abs(60*sumxx/sumxy-tempo)<.45)tempo=60*sumxx/sumxy;
    if(Math.abs(tempo-Math.round(tempo))<.065)tempo=Math.round(tempo);
    tempo=Math.round(tempo*100)/100;
    const confidence=clamp(matches.size/Math.max(4,span)*(.98-Math.min(.62,(median(errors)??.1)*5)),0,1);
    let interval=60/tempo, inferred=Math.max(1,Math.round((seconds-anchor)/interval/meter));
    const gridEnd=anchor+beats*interval, targetDuration=beats*60/bpm;
    const near=(Math.abs(tempo-bpm)<=.16 && Math.abs(seconds-anchor-targetDuration)<interval*.95);
    const pins=[];
    let drift=0;
    for(let i=meter;i<beats-.25 && i<4096;i+=meter){
      let e=matches.get(i);if(!e)continue;
      if(e.t>=Math.min(seconds,gridEnd)-.04) continue;
      let dev=e.t-anchor-i*interval;
      if(Math.abs(dev)>.103)continue;
      if(Math.abs(dev)>.012)drift++;
      pins.push([i,Math.round(rate*e.t)]);
    }
    const moving=!resolved && confidence>=.48 && pins.length>=2 && drift>=Math.max(2,pins.length*.33);
    const mismatch=Math.abs(seconds-anchor-beats*interval)>.85*interval;
    let mode=near&&!moving?'trim':moving?'drift':'fit';
    let end=near&&!moving?seconds:Math.min(seconds,gridEnd);
    if(!mismatch && Math.abs(gridEnd-seconds)<.09)end=seconds;
    const ok=!mismatch && confidence>=.36 && end>anchor && (mode==='trim'||((end-anchor)/targetDuration>=.74 && (end-anchor)/targetDuration<=1.34));
    return {tempo,confidence:Math.round(confidence*100),start:anchor,end,bars:inferred,mode,pins,ok,
      detail:confidence<.36?'Uncertain pulse. Choose a drum reference or set anchors.':mismatch?'Source length differs from the selection. Check bar count.':!ok?'Stretch is outside the supported range.':resolved?'Multiple pulses. Selection timing fits. Check the first and last beat.':mode==='trim'?'Steady pulse. Keep speed and trim or pad.':moving?'Variable bar timing. Check proposed markers.':'Match duration while preserving pitch.'};
  }
  function need(test,msg='This FL template is incompatible. Use the original Empty template or drag the stems.'){if(!test)throw Error(msg)}
  function u(n,len=4){return Array.from({length:len},(_,i)=>(n>>>(8*i))&255)}
  function read(b,i=0,n=4){let a=0;for(let k=0;k<n;k++)a+=b[i+k]*2**(8*k);return a}
  function label(s){let a=[];for(let i=0;i<s.length;i++)a.push(...u(s.charCodeAt(i),2));return a.concat([0,0])}
  function put(b,i,n,len=4){b.splice(i,len,...u(n,len))}
  function decode(b){
    const chars=(a,n)=>String.fromCharCode(...b.slice(a,a+n));
    need(b.length>=128&&b.length<2000000&&chars(0,4)==='FLhd'&&chars(14,4)==='FLdt'&&read(b,18)+22===b.length);
    let e=[],p=22;
    while(p<b.length){
      let id=b[p++],n=[1,2,4][id>>6];
      if(id>=192){let bit=0,j;n=0;do{need(p<b.length&&bit<32);j=b[p++];n+=(j&127)*2**bit;bit+=7}while(j&128)}
      need(p+n<=b.length&&e.length<18000);
      e.push([id,Array.from(b.slice(p,p+n))]);p+=n;
    }return e;
  }
  function encode(header,events){
    const data=[];
    for(const [k,v] of events){
      data.push(k);let n=v.length;
      if(k>=192){while(n>=128){data.push((n&127)|128);n>>>=7}data.push(n)}
      else need(n===[1,2,4][k>>6]);
      for(const q of v)data.push(q)
    }
    return Array.from(header).concat(u(data.length),data)
  }
  function project({template,files,bpm,start,beats,meter,padded,title}){
    need(files.length>=1&&files.length<=48 && bpm>=10&&bpm<=999 && start>=0 && start<=1e5 && beats>0&&beats<=15000 && Number.isInteger(meter)&&meter>=1&&meter<=16,'Invalid FL range or stem count.');
    need(files.every(f=>f.file && !/[\\/\0:]/.test(f.file)&&/\.wav$/i.test(f.file)&&f.name&&f.name.length<=120),'Invalid stem name.');
    const e=decode(template),h=Array.from(template.slice(0,18)),ppq=read(h,12,2);put(h,10,files.length,2);
    const channel=e.findIndex(r=>r[0]===64),arr=e.findIndex(r=>r[0]===99),clips=e.findIndex(r=>r[0]===233);
    need(channel>0&&arr>channel&&clips>arr&&e[clips][1].length===0&&e.filter(r=>r[0]===64).length===1&&e.some(r=>r[0]===156)&&ppq===96);
    need(!e.some(([id,d])=>(id===196&&d.length>2)||id===224||id===213));
    let z=[],palette=[[42,174,151,0],[235,145,87,0],[87,149,203,0],[183,127,202,0],[205,169,96,0]];
    let col=i=>palette[i%palette.length];
    for(let [k,d] of e.slice(0,channel)){
      // Do not inherit project paths, author, genre, URL or registration metadata.
      if(k===200)continue;
      if([202,206,207].includes(k))d=label('');
      if(k===156)d=u(Math.round(bpm*1000));if(k===9)d=[1];if(k===17)d=[meter];if(k===18)d=[4];
      if(k===194)d=label(title||'Barline');if(k===195)d=label('');
      if(k===237)d=Array(16).fill(0);
      z.push([k,d])
    }
    const begin=padded?0:Math.round(start*ppq), end=Math.round((start+beats)*ppq),length=end-begin;
    need(length>0,'Selection too short for FL Studio.');
    let placements=[];
    files.forEach(({name,file},i)=>{
      for(let [k,v]of e.slice(channel,arr)){
        let d=v.slice();
        if(k===196)continue;
        if(k===64)d=u(i,2);if(k===21)d=[4];if(k===203)d=label(name);
        if(k===128)d=col(i);if(k===41)d=[1];if(k===104)d=u(i+1,2);if(k===143)d=u(2);
        if(k===86)d=u(256,2);if(k===221)d=[0,0,0,0,244,1,0,0,0];
        if(k===212){need(d.length>=24);put(d,20,3)}
        if(k===215){need(d.length>=157);put(d,0,140);put(d,4,0);put(d,8,1);put(d,44,3);put(d,48,0);put(d,62,1,2);put(d,83,1);d[156]=1}
        // Unity FL audio clip gain, distinct from the sampler channel default.
        if(k===219)put(d,4,10000);if(k===209)put(d,8,10000);
        z.push([k,d]);
      }
      z.push([196,label(file)],[170,u(0xffffffff)],[51,[0]]);
      let c=Array(80).fill(0);
      put(c,0,begin);put(c,4,20480,2);put(c,6,i,2);put(c,8,length);put(c,12,499-i,2);
      c.splice(16,8,120,0,64,0,64,100,128,128);put(c,24,0xbf800000);put(c,28,0xbf800000);
      put(c,32,i+1);put(c,52,0x3f800000);put(c,68,0x3ff00000);
      placements.push(...c);
    });
    z.push([99,[0,0]],[241,label('Barline  /  '+bpm+' BPM')],[36,[0]],[233,placements]);
    const n=files.length,indices=e.map((v,i)=>v[0]===236?i:-1).filter(i=>i>=0),param=e.findIndex(v=>v[0]===225);
    need(indices.length>=3&&param>indices[indices.length-1]);
    const count=indices.length-2,total=Math.max(n,count);
    let lane=-1;
    for(let [k,v]of e.slice(clips+1,indices[0]-1)){
      let d=v.slice();
      if(k===238){
        lane=read(d)-1;
        if(lane>=0&&lane<n){d.splice(4,4,...col(lane));d[12]=1;put(d,13,0x3f400000)}
      }
      if(k===43 && lane>=0 && lane<n && z[z.length-1][0]===238){z.push([43,[1]],[239,label(files[lane].name)]);continue}
      if(k===103)d=u(total+2,2);z.push([k,d])
    }
    need(lane+1>=n);
    for(let i=0;i<=total+1;i++){
      const ref=i===total+1?count+1:Math.min(i,count);
      const block=e.slice(indices[ref]-1,ref===count+1?param:indices[ref+1]-1);
      need(block[0][0]===42);
      if(i>0&&i<=n)z.push([149,col(i-1)],[42,[1]],[204,label(files[i-1].name)],...block.slice(1));
      else z.push(...block);
    }
    const params=e[param][1].slice();
    if(total>count){
      let cut=params.length;const controls=[];
      for(let p=0;p<params.length;p+=12){
        const track=read(params,p+6,2)>>6;
        if(track===448+count)controls.push(params.slice(p,p+12));
        if(track===949){cut=p;break}
      }
      need(controls.length>0);
      let add=[];
      for(let i=count+1;i<=total;i++)for(const c of controls){const row=c.slice();put(row,6,read(row,6,2)+(i-count)*64,2);add.push(...row)}
      params.splice(cut,0,...add)
    }
    z.push([225,params],...e.slice(param+1));
    const bytes=encode(h,z), check=decode(bytes);
    need(check.filter(([k])=>k===196).length===n && check.filter(([k])=>k===236).length===total+2);
    return bytes;
  }
  return {project,analyse,decode};
})();
if(typeof module!=='undefined')module.exports=BarlineEngine;
