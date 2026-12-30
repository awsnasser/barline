'use strict';
const assert=require('node:assert/strict');
require('node:http').createServer=()=>({once(){},listen(a,b,f){f()},address(){return{port:45678}},close(){},closeAllConnections(){}});
const {dispatch}=require('../Dist/suno.cjs');
const calls=[],events=[];
const tools=[
  ['sounds-create',{description:{type:'string',maxLength:420},bpm:{type:'integer'},duration_seconds:{type:'number',minimum:1,maximum:60},sound_type:{type:'string',enum:['loop','one_shot']},idempotency_key:{type:'string'}}],
  ['suno.audio_create',{gpt_description_prompt:{type:'string'},make_instrumental:{type:'boolean'},custom_mode:{type:'boolean'},idempotency_key:{type:'string'}}],
  ['audio-retrieve',{job_id:{type:'string'}}]
];
const log=process.stdout.write.bind(process.stdout);
process.stdout.write=s=>{events.push(JSON.parse(s));return true};
global.fetch=async(url,opts)=>{
  assert.equal(String(url),'https://api.suno.com/mcp');
  if(!opts.body||opts.method==='GET')return new Response(null,{status:405});
  const msg=JSON.parse(opts.body);let result;
  if(msg.method==='initialize')result={protocolVersion:msg.params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'fixture',version:'0'}};
  else if(msg.method==='notifications/initialized')return new Response(null,{status:202});
  else if(msg.method==='tools/list')result={tools:tools.map(([name,properties])=>({name,inputSchema:{type:'object',properties}}))};
  else if(msg.method==='tools/call'){
    calls.push(msg.params);
    const body=msg.params.name==='audio-retrieve'?{clips:[{clip_id:'audio-test',title:'Test',status:'complete',audio_url:'https://cdn1.suno.ai/test.mp3'}]}:{job_id:'local-job',status:'pending'};
    result={content:[{type:'text',text:JSON.stringify(body)}]};
  }else throw Error('Unexpected call');
  return new Response(JSON.stringify({jsonrpc:'2.0',id:msg.id,result}),{headers:{'Content-Type':'application/json'}});
};
async function ask(req){await dispatch(req);return events.pop()}
const range={kind:'loop',prompt:'وصف تجربة',follow:true,bpm:128,beats:32,meter:4};
(async()=>{
 await ask({cmd:'connect'});
 const review=await ask({cmd:'compose',range});
 assert.equal(review.event,'review');assert(review.review.includes('8 bars'));assert(review.review.includes(range.prompt));assert(!review.review.includes('idempotency'));
 await assert.rejects(ask({cmd:'generate',ticket:review.ticket}));
 await assert.rejects(ask({cmd:'generate',ticket:'wrong',confirmed:true}));
 assert.equal(calls.length,0);
 log('PASS Offline prompt review and no generation without explicit consent\n');
 const send={cmd:'generate',confirmed:true,ticket:review.ticket,args:{description:'replacement'}};
 const result=await ask(send);
 assert(result.canCheck);assert.equal(calls.length,1);assert(calls[0].arguments.description.includes(range.prompt));
 assert.equal(calls[0].arguments.duration_seconds,15);assert.equal(calls[0].arguments.sound_type,'loop');
 await assert.rejects(ask(send));assert.equal(calls.length,1);
 log('PASS Confirmed prompt is immutable and single use\n');
 const done=await ask({cmd:'check'});assert(!done.canCheck);assert.equal(done.tracks[0].id,'audio-test');
 assert.deepEqual(calls[1],{name:'audio-retrieve',arguments:{job_id:'local-job'}});
 await assert.rejects(ask({cmd:'check'}));
 log('PASS Check status retrieves results without generating again\n');
 const shot=await ask({cmd:'compose',range:{...range,kind:'shot',follow:false}});
 await ask({cmd:'generate',confirmed:true,ticket:shot.ticket});
 assert.equal(calls.at(-1).arguments.sound_type,'one_shot');assert(!('bpm' in calls.at(-1).arguments));assert(!('duration_seconds' in calls.at(-1).arguments));
 log('PASS Free one-shot skips arrangement duration and tempo\n');
 const song=await ask({cmd:'compose',range:{...range,kind:'song',instrumental:false,follow:false}});
 await ask({cmd:'generate',confirmed:true,ticket:song.ticket});
 assert.equal(calls.at(-1).name,'suno.audio_create');assert.equal(calls.at(-1).arguments.make_instrumental,false);
 assert(calls.at(-1).arguments.gpt_description_prompt.includes(range.prompt));
 log('PASS Song with vocals uses the connected music action\n');
 const test=await ask({cmd:'compose',range});await ask({cmd:'cancel-review',ticket:test.ticket});
 await assert.rejects(ask({cmd:'generate',confirmed:true,ticket:test.ticket}));
 await assert.rejects(ask({cmd:'compose',range:{...range,prompt:'  '}}));
 await assert.rejects(ask({cmd:'compose',range:{...range,beats:256}}));
 await assert.rejects(ask({cmd:'compose',range:{...range,prompt:'x'.repeat(430)}}));
 assert.equal(calls.length,4);
 log('PASS Cancellation, empty prompts, duration and schema limits block generation\n');
})().catch(e=>{console.error(e);process.exitCode=1});
