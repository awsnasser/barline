'use strict';
const assert=require('node:assert/strict'),path=require('node:path'),fs=require('node:fs'),os=require('node:os');
const engine=require('../Shared/engine.js'),{job,read,write}=require('../Windows/media.cjs');
const grid={bpm:128,beats:32,meter:4,start:0};
function analyse(bpm=128,drift=0,beats=32,rate=48000){
  const events=Array.from({length:32},(_,i)=>[Math.round(rate*(.084+i*60/bpm+Math.sin(Math.PI*i/8)*drift)),i%4?.8:1]);
  return engine.analyse({...grid,beats,rate,seconds:.084+32*60/bpm,events});
}
for(const sr of [44100,48000,96000])for(const bpm of [75,96,120,124.5,128,145]){
  let v=analyse(bpm,0,32,sr);assert(Math.abs(v.tempo-bpm)<.05,JSON.stringify(v));assert(Math.abs(v.start-.084)<1/sr);
}
assert(!analyse(128,0,64).ok);
assert.equal(analyse(124).mode,'fit');assert.equal(analyse(128).mode,'trim');
for(const d of [.021,.04,.06]){
  let a=analyse(128,d);assert(a.ok&&a.mode==='drift'&&a.pins.length===7,JSON.stringify(a));
}
assert.throws(()=>engine.analyse({...grid,events:[],rate:48000,seconds:15}));
console.log('PASS constant and variable tempo, start offsets, three sample rates, wrong length and silence');
const fast=Array.from({length:48},(_,i)=>[6000+15000*i,1]);
const accents=Array.from({length:32},(_,i)=>[428+22500*i,.71]);
const ambiguous={...grid,seconds:15.16,rate:48000,liveStart:true,events:fast.concat(accents).sort((a,b)=>a[0]-b[0])};
const mixed=engine.analyse(ambiguous);
assert(mixed.ok && mixed.start===0 && mixed.tempo===128 && mixed.mode==='trim');
const alternate=engine.analyse({...ambiguous,events:fast,liveStart:false});
assert(!alternate.ok && alternate.tempo===192);
console.log('PASS secondary pulse uses a supported grid, independent fast pulse retains its own tempo');
let root=fs.mkdtempSync(path.join(os.tmpdir(),'Barline-QA-'));
try{
  const rate=48000,n=724032;
  let files=[0,1].map(j=>{
    let f=path.join(root,j+'.wav'),samples=new Float32Array(n*2);
    for(let i=0;i<32;i++){
      let pos=4032+i*22500+Math.round(Math.sin(Math.PI*i/8)*1920);
      samples[pos*2]=(j?-.5:.5);samples[pos*2+1]=j?-.1:.1;
    }
    write(f,{rate,samples,frames:n,channels:2},{frames:n,pad:0,from:0,to:n,rate,n,slices:[]});return f
  });
  const opts={cmd:'render',mode:'smart',root,files,names:['Drums','Mirror'],range:grid};
  const {peaks}=job({...opts,cmd:'wave'});
  assert.equal(peaks.length,128);
  assert.equal(peaks.filter(x=>x===1).length,32);
  assert.equal(peaks.filter(x=>x===0).length,96);
  assert.equal(fs.readdirSync(root).length,2);
  console.log('PASS Windows reference waveform matches the source and creates no render');
  let out=job(opts);
  assert.equal(out.mode,'drift');
  const [a,b]=out.paths.map(read);assert.equal(a.frames,720000);
  for(let i=0;i<32;i+=4)assert.equal(a.samples[i*45000],.5,'Anchor '+i);
  assert(!a.samples.some((s,i)=>s+b.samples[i]!==0));
  let padded=job({...opts,mode:'trim',range:{...grid,start:8},pad:true});
  assert.equal(read(padded.paths[0]).frames,900000);
  assert.throws(()=>job({...opts,files:[files[0],out.paths[1]]}),/sample rate/);
  assert.throws(()=>job({...opts,range:{...grid,bpm:0}}));
  console.log('PASS Windows audio core. Shared stereo timing, phase cancellation, anchor positions, padding and mismatch handling');
  if(process.env.FLTEM){
    const template=fs.readFileSync(process.env.FLTEM);
    for(let n of [1,4,17,48]){
      let tracks=Array.from({length:n},(_,i)=>({file:i+'.wav',name:'Channel '+i}));
      let data=engine.project({...grid,template,files:tracks,start:16}),ev=engine.decode(data);
      const get=k=>ev.filter(e=>e[0]===k).map(e=>Buffer.from(e[1]));
      assert.deepEqual(get(104).map(x=>x.readUInt16LE()),tracks.map((_,i)=>i+1));
      assert.deepEqual(get(204).map(x=>x.toString('utf16le').slice(0,-1)),tracks.map(t=>t.name));
      let clips=get(233)[0];assert.equal(clips.length,80*n);
      for(let i=0;i<n;i++){
        assert.equal(clips.readUInt32LE(i*80),1536);
        assert.equal(clips.readUInt32LE(i*80+8),3072);
        assert.equal(clips.readUInt16LE(i*80+12),499-i);
      }
    }
    const tagged=Buffer.from(template);
    // Plant recognisable tags in a temporary project without writing to the template.
    const fixture=engine.decode(tagged);let pos=22,blocks=[];
    for(const [kind,v] of fixture){
      const start=pos;pos++;if(kind>=192){while(tagged[pos++]&128){}}
      pos+=v.length;
      if([195,200,202,206,207].includes(kind)){
        const marker=Buffer.from('fixture-private-tag\0','utf16le');
        blocks.push(Buffer.from([kind,marker.length]),marker);
      }else blocks.push(tagged.subarray(start,pos));
    }
    const custom=Buffer.concat([tagged.subarray(0,22),...blocks]);custom.writeUInt32LE(custom.length-22,18);
    const clean=Buffer.from(engine.project({...grid,template:custom,files:[{name:'Test',file:'01 Test.wav'}]}));
    assert(!clean.includes(Buffer.from('fixture-private-tag','utf16le')));
    console.log('PASS FL output discards template identity fields');
    assert.throws(()=>engine.project({...grid,files:[{name:'x',file:'../x.wav'}],template}));
    assert.throws(()=>engine.project({...grid,files:[{name:'x',file:'x.wav'}],template:template.subarray(0,120)}));
    console.log('PASS template, 1/4/17/48 Playlist lanes, start bar, durations, insert routing, names and invalid inputs');
  }else console.log('SKIP FL template checks. Set FLTEM to the installed stock Empty.flp.');
}finally{fs.rmSync(root,{force:true,recursive:true})}
