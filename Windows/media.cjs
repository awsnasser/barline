'use strict';
const fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {spawnSync}=require('node:child_process');
const engine=require(fs.existsSync(path.join(__dirname,'engine.js'))?'./engine.js':'../Shared/engine.js');
const max=48000*60*15;
function need(v,m='Unsupported or damaged audio. Export mono or stereo WAV.'){if(!v)throw Error(m)}
function read(file){
  need(fs.statSync(file).size<760000000,'Use a shorter export.');
  const b=fs.readFileSync(file),id=i=>b.toString('ascii',i,i+4);
  need(id(0)==='RIFF'&&id(8)==='WAVE');
  let f=0,d=0,n=0;
  for(let p=12;p+8<=b.length;){
    let size=b.readUInt32LE(p+4);
    need(size<=b.length-p-8);
    if(id(p)==='fmt '&&size>=16)f=p+8;
    if(id(p)==='data'){d=p+8;n=size}
    p+=8+size+(size%2);
  }
  need(d&&f&&n);
  const channels=b.readUInt16LE(f+2),rate=b.readUInt32LE(f+4),bytes=b.readUInt16LE(f+14)/8;
  let format=b.readUInt16LE(f);
  if(format===65534&&b.readUInt32LE(f-4)>=40)format=b.readUInt16LE(f+24);
  const frames=n/(channels*bytes);
  need([1,2].includes(channels)&&rate>=8000&&rate<=192000&&Number.isInteger(frames)&&frames<=max&&frames>1);
  need(format===1&&[1,2,3,4].includes(bytes)||format===3&&bytes===4);
  let samples=new Float32Array(frames*channels),peak=0;
  for(let i=0;i<samples.length;i++,d+=bytes){
    const v=format===3?b.readFloatLE(d):bytes===1?(b[d]-128)/128:b.readIntLE(d,bytes)/2**(8*bytes-1);
    need(Number.isFinite(v),'Invalid audio sample.');
    samples[i]=v;peak=Math.max(peak,Math.abs(v));
  }
  const liveStart=samples.subarray(0,channels*Math.floor(rate*.002)).some(v=>Math.abs(v)>Math.max(.0005,peak*.008));
  return {samples,rate,channels,frames,liveStart};
}
function attacks({samples:s,rate,frames,channels:c}){
  const h=Math.floor(rate*.002),rows=[];
  let floor=0,peak=0,prev=0;
  for(let p=0;p<frames;p+=h){
    let at=p,edge=0,amp=0;
    for(let i=p;i<Math.min(p+h,frames);i++){
      let a=Math.max(Math.abs(s[i*c]),Math.abs(s[i*c+c-1]));
      if(a-prev>edge){at=i;edge=a-prev}
      prev=a;amp=Math.max(amp,a);
    }
    let strength=amp-floor*1.4;
    if(strength>.0002&&strength>amp*.18){
      const last=rows.at(-1);
      if(!last||at-last[0]>=h*10)rows.push([at,strength]);
      else if(strength>last[1])rows[rows.length-1]=[at,strength];
    }
    peak=Math.max(peak,amp);floor=floor*.87+amp*.13;
  }
  return rows.filter(x=>x[1]>=peak*.038);
}
// One overlap map is applied to every stem so stereo and inter-stem timing stay linked.
function plan(ref,range,mode,from,to,pins,padded){
  const {rate,frames:n,channels:c,samples:x}=ref;
  let pad=padded?Math.round(range.start*60/range.bpm*rate):0;
  const frames=Math.round((range.beats+(padded?range.start:0))*60/range.bpm*rate)-pad;
  need(pad+frames<=max&&frames>0&&from>=0&&to<=n&&from<to,'Check the range or shorten the selection.');
  const hop=Math.floor(rate*.032),fade=Math.floor(rate*.012),radius=Math.floor(rate*.006);
  let slices=[],marks=[[0,from]];
  const g={frames,pad,hop,fade,slices,from,to,marks,rate,n};
  if(mode==='trim'){marks.push([frames,from+frames]);return g}
  if(mode==='drift')for(const [beat,frame]of pins)marks.push([Math.round(frames*beat/range.beats),frame]);
  marks.push([frames,to]);
  for(let i=1;i<marks.length;i++){
    let [a,b]=marks[i-1],[d,s]=marks[i],ratio=(s-b)/(d-a);
    need(d>a&&ratio>=.74&&ratio<=1.34,'Stretch exceeds 0.74–1.34×. Check timing and bar count.');
  }
  if(marks.every(([d,s])=>s-d===from))return g;
  let idx=1,last=from;
  for(let d=0;d<frames;d+=hop){
    while(marks[idx][0]<=d)idx++;
    const [a,b]=marks[idx-1],[z,y]=marks[idx],ctr=Math.min(frames,d+Math.floor(hop/2));
    let pred=b+Math.round((ctr-a)*(y-b)/(z-a))-(ctr-d),s=pred;
    if(!d)s=from;
    else if(z<=d+hop+fade+hop/3)s=y-(z-d);
    else if(d-a<fade+hop/3)s=b+d-a;
    else if(last+hop+fade<to){
      let lo=Math.max(from,pred-radius),hi=Math.min(to-fade,pred+radius),step=Math.max(2,Math.floor(rate/11000));
      function sweep(l,h,by,stride){
        let best=-Infinity;
        for(let j=l;j<=h;j+=by){
          let dot=0,energy=1e-12;
          for(let k=0;k<fade;k+=stride)for(let ch=0;ch<c;ch++){
            let u=x[(last+hop+k)*c+ch],v=x[(j+k)*c+ch];
            dot+=u*v;energy+=u*u+v*v;
          }
          const score=2*dot/energy-.065*Math.abs(j-pred)/radius;
          if(score>best){s=j;best=score}
        }
      }
      sweep(lo,hi,step,Math.max(2,Math.floor(fade/90)));
      sweep(Math.max(lo,s-step),Math.min(hi,s+step),1,Math.max(1,Math.floor(fade/270)));
    }
    last=Math.max(from,Math.min(to-1,s));slices.push(last);
  }
  return g;
}
function write(f,a,g){
  const {frames,pad,rate,from,to,fade,hop,slices}=g,{channels:c,samples:x}=a;
  need(a.rate===rate&&a.frames===g.n,'Stems must share a sample rate and length. Export the same range together.');
  const size=(pad+frames)*c*4,h=Buffer.alloc(44);
  h.write('RIFF');h.writeUInt32LE(size+36,4);h.write('WAVEfmt ',8);h.writeUInt32LE(16,16);
  h.writeUInt16LE(3,20);h.writeUInt16LE(c,22);h.writeUInt32LE(rate,24);h.writeUInt32LE(rate*c*4,28);
  h.writeUInt16LE(c*4,32);h.writeUInt16LE(32,34);h.write('data',36);h.writeUInt32LE(size,40);
  let fd=fs.openSync(f,'wx');
  try{
    fs.writeFileSync(fd,h);
    let block=Buffer.alloc(32768*c*4);
    for(let p=0;p<pad+frames;p+=32768){
      let count=Math.min(32768,pad+frames-p);
      for(let i=0;i<count;i++){
        const d=p+i-pad,k=Math.floor(d/hop),off=d-k*hop;
        let mix=slices.length&&k>0&&off<fade?.5-.5*Math.cos(Math.PI*(off+1)/(fade+1)):1;
        for(let j=0;j<c;j++){
          let v=0;
          if(d>=0){
            let s=slices.length?slices[k]+off:from+d;
            if(s<to)v=x[s*c+j];
            if(mix!==1){let r=slices[k-1]+hop+off;v=v*mix+(1-mix)*(r<to?x[r*c+j]:0)}
          }
          block.writeFloatLE(v,(i*c+j)*4);
        }
      }
      fs.writeFileSync(fd,block.subarray(0,count*c*4));
    }
  }finally{fs.closeSync(fd)}
  need(fs.statSync(f).size===44+size,'Could not verify the output length.');
}
function convert(src,tmp,i){
  const ext=path.extname(src).toLowerCase();
  if(['.wav','.wave'].includes(ext))return src;
  need(['.mp3','.m4a'].includes(ext));
  let out=path.join(tmp,i+'.wav');
  const proc=spawnSync('ffmpeg',['-v','error','-nostdin','-protocol_whitelist','file','-f',ext==='.mp3'?'mp3':'mov','-i',src,'-map','0:a:0','-map_metadata','-1','-c:a','pcm_f32le','-fs','760000000',out],{windowsHide:true,timeout:150000});
  need(proc.status===0,'MP3/M4A requires FFmpeg on PATH. Check the file or export WAV.');
  return out;
}
function job(r){
  const {bpm,beats,start,meter}=r.range;
  need([bpm,beats,start,meter].every(Number.isFinite)&&bpm>=10&&bpm<=999&&beats>0&&beats<=15000&&start>=0&&start<=1e5&&Number.isInteger(meter)&&meter>0&&meter<=16,'Invalid selection.');
  if(r.cmd==='project'){
    need(path.basename(r.template).toLowerCase()==='empty.flp'&&fs.statSync(r.template).size<2000000,'Choose the stock Empty.flp.');
    const files=r.paths.map((p,i)=>{
      const f=read(p);
      need(Math.abs(f.frames-(beats+(r.pad?start:0))*60/bpm*f.rate)<1.1,'Render the stems again for this selection.');
      return {file:path.basename(p),name:r.names[i]};
    });
    let bytes=engine.project({...r.range,template:fs.readFileSync(r.template),files,padded:r.pad});
    let flp=path.join(path.dirname(r.paths[0]),'Barline-'+require('node:crypto').randomUUID().slice(0,8)+'.flp');
    fs.writeFileSync(flp,Buffer.from(bytes),{flag:'wx'});return {flp};
  }
  need(r.files?.length>0&&r.files.length<=48,'Select 1 to 48 files.');
  const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'barline-'));
  let folder;
  try{
    let input=convert(r.files[0],tmp,0),ref=read(input),rate=ref.rate;
    if(r.cmd==='wave'){
      const peaks=Array(128).fill(0),s=ref.samples;
      let max=0;
      for(let i=0;i<s.length;i++){
        const k=Math.floor(i*peaks.length/s.length);
        const v=Math.abs(s[i]);if(v>peaks[k])peaks[k]=v;if(v>max)max=v;
      }
      return {peaks:peaks.map(v=>max?Math.sqrt(v/max):0)};
    }
    let est,mode=r.mode,from=Math.round((r.sourceIn||0)*rate),to=r.sourceOut?Math.round(r.sourceOut*rate):ref.frames;
    if(mode==='smart'||mode==='drift'||r.cmd==='analyse'){
      est=engine.analyse({...r.range,rate,seconds:ref.frames/rate,liveStart:ref.liveStart,events:attacks(ref)});
      if(r.cmd==='analyse')return est;
      if(mode==='smart'){need(est.ok,est.detail+' Detected '+est.tempo+' BPM and '+est.bars+' bars.');mode=est.mode;from=Math.round(est.start*rate);to=Math.round(est.end*rate)}
    }
    if(mode==='drift')need(est?.pins?.length,'No stable bar markers found. Try Fit length.');
    const g=plan(ref,r.range,mode,from,to,est?.pins||[],r.pad);
    fs.mkdirSync(r.root,{recursive:true});
    folder=fs.mkdtempSync(path.join(r.root,'Barline '+bpm+' BPM '));
    const paths=r.files.map((src,i)=>{
      let safe=r.names[i].normalize('NFKD').replace(/[^a-z0-9 _-]/gi,'').trim().slice(0,54)||'Stem';
      let p=path.join(folder,String(i+1).padStart(2,'0')+' '+safe+'.wav');
      write(p,i===0?ref:read(convert(src,tmp,i)),g);return p
    });
    if(input!==r.files[0]){let copy=path.join(folder,'Reference.wav');fs.copyFileSync(input,copy);input=copy}
    return {paths,folder,input,estimate:est,mode,marks:g.marks,pad:g.pad,frames:g.frames,rate};
  }catch(e){if(folder)fs.rmSync(folder,{recursive:true,force:true});throw e}
  finally{fs.rmSync(tmp,{recursive:true,force:true})}
}
if(require.main===module){
  try{process.stdout.write(JSON.stringify(job(JSON.parse(fs.readFileSync(0,'utf8').replace(/^\uFEFF/,'')))))}
  catch(e){process.stdout.write(JSON.stringify({error:e.message}));process.exitCode=1}
}
module.exports={job,read,write,attacks,plan};
