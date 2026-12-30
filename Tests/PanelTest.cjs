'use strict';
const http=require('node:http');
http.createServer=()=>({once(){},listen(a,b,f){f()},address(){return{port:45678}},close(){},closeAllConnections(){}});
const assert=require('node:assert/strict'),{dispatch,summary,safeURL}=require('../Dist/suno.cjs');
const example='00000000-0000-4000-8000-000000000001';
const tools={
 'account-me':{},'account-usage':{},'audio-costs':{},
 'library-list':{limit:{type:'integer'}},'library-search':{query:{type:'string'},page_size:{type:'integer'}},
 'audio-download':{clip_id:{type:'string'},confirm:{type:'boolean'}},
 'sounds-create':{description:{type:'string'},tempo:{type:'number'},duration_seconds:{type:'number'},instrumental:{type:'boolean'},mode:{enum:['sample','loop']},idempotency_key:{type:'string'}}
};
const data={
 'account-me':{profile:{id:'skip'}},
 'account-usage':{credits:{remaining:17},download_credits_remaining:2},
 'audio-costs':{sounds_create:{default_cost:1}},
 'library-list':{clips:[{id:example,title:'Test',duration:15,preview_url:'https://cdn1.suno.ai/test.mp3?demo=1'},{id:'x',title:'bad link',preview_url:'https://invalid.local/a.wav'}]},
 'library-search':{items:[{clip_id:example,title:'Search',status:'ready'},{type:'job',id:'job-01',audio_url:'https://cdn1.suno.ai/a.mp3'}]},
 'audio-download':{status:'requires_credit',download_credits_remaining:2}
};
let calls=[],responses=[];
global.fetch=async(url,opts)=>{
  assert.equal(String(url),'https://api.suno.com/mcp');
  if(opts.method==='GET'||!opts.body)return new Response(null,{status:405});
  const msg=JSON.parse(opts.body);let result;
  if(msg.method==='initialize')result={protocolVersion:msg.params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'stub',version:'0'}};
  else if(msg.method==='notifications/initialized')return new Response(null,{status:202});
  else if(msg.method==='tools/list')result={tools:Object.entries(tools).map(([name,properties])=>({name,inputSchema:{type:'object',properties}}))};
  else if(msg.method==='tools/call'){
    calls.push(msg.params);assert.notEqual(msg.params.name,'sounds-create');
    result={content:[{type:'text',text:JSON.stringify(data[msg.params.name])}]};
  }else throw Error('Unexpected method');
  return new Response(JSON.stringify({jsonrpc:'2.0',id:msg.id,result}),{headers:{'Content-Type':'application/json'}});
};
const print=process.stdout.write.bind(process.stdout);process.stdout.write=s=>{responses.push(JSON.parse(s));return true};
async function ask(r){await dispatch(r);return responses.pop()}
(async()=>{
  await ask({cmd:'connect'});
  const range={prompt:'Test',bpm:128,meter:4,beats:32};
  let a=JSON.parse((await ask({cmd:'draft',range})).output),b=JSON.parse((await ask({cmd:'draft',range})).output);
  assert.equal(calls.length,0);assert.equal(a.duration_seconds,15);assert.equal(a.mode,'loop');assert.equal(a.tempo,128);assert.notEqual(a.idempotency_key,b.idempotency_key);assert(a.description.includes('8 bars'));
  await assert.rejects(ask({cmd:'draft',range:{...range,beats:-1}}));
  print('PASS Generate Selection drafts, zero generation calls, duration and unique request IDs\n');
  const info=await ask({cmd:'overview'});
  assert.deepEqual(info.stats,{balance:17,downloads:2});assert.equal(info.prices[0].amount,1);
  assert.deepEqual(summary({},'account-usage',safeURL).stats,{});
  let lib=await ask({cmd:'library'});
  assert.equal(lib.tracks[0].stream,'https://cdn1.suno.ai/test.mp3?demo=1');assert.equal(lib.tracks[1].stream,null);
  lib=await ask({cmd:'library',query:'Test'});
  assert.equal(lib.tracks.length,1);assert.equal(lib.tracks[0].id,example);assert.equal(calls.at(-1).arguments.query,'Test');
  print('PASS balance and download credits, reported rates, library search, preview and job filtering\n');
  let confirmation=await ask({cmd:'call',name:'audio-download',args:{clip_id:example},confirmed:true});
  assert(confirmation.stats.requiresCredit);assert.equal(confirmation.stats.downloads,2);assert(!calls.at(-1).arguments.confirm);
  assert.equal(calls.length,6);
  print('PASS download credit request waits for a separate decision\n');
})().catch(e=>{console.error(e);process.exitCode=1});
