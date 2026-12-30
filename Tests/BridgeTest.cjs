const http=require("node:http");http.createServer=()=>({once(){},listen(a,b,f){f()},address(){return {port:45678}},close(){},closeAllConnections(){}});
const assert=require('node:assert/strict'), {expose,extract,dispatch,safeURL}=require('../Dist/suno.cjs')
const tools = [
 {name:'sounds_create',inputSchema:{type:'object',required:['description'],properties:{duration:{type:'number'},description:{type:'string'},mode:{type:'string',enum:['loop','sample']}}}},
 {name:'audio-download',inputSchema:{type:'object',properties:{clip_id:{type:'string'},format:{type:'string',enum:['wav','mp3']}}}},
 {name:'delete-account'},{name:'audio-settings'}];
assert.equal(expose(tools).length,2);assert(expose(tools)[0].fields[0].required)
assert(!safeURL('http://suno.com/'));assert(!safeURL('https://suno.com.example.org/file.wav'));assert(safeURL('https://cdn1.suno.ai/file.wav'));
const report=extract({structuredContent:{clips:[{clip_id:'123',title:'A test',audio_url:'https://cdn1.suno.ai/file.wav?signature=ignore'}]}});
assert.equal(report.ids[0].value,'123');assert.equal(report.links.length,1);assert(!report.output.includes('ignore'))
const base='https://suno-data-uploads.s3.amazonaws.com/studio/uploads/01234567-89ab-cdef-0123-456789abcdef.wav';
const full=base+'?response-content-type=audio%2Fwav&response-content-disposition=filename%3DTest.wav&Signature=stub-only%3D&Expires=1234';
assert(!safeURL(full));assert(safeURL(full,true));
const escaped=JSON.stringify({status:'ok',format:'wav',url:full}).replaceAll('&','\\u0026');
const got=extract({content:[{type:'text',text:escaped}]});
assert.deepEqual(got.links,[full]);assert.equal(JSON.parse(got.output).url,base);
assert(!got.output.includes('Signature'));assert(!got.output.includes('stub-only'));
for(const bad of [base.replace('uploads.s3','uploads.fake.s3'),base.replace('studio','other'),base.replace('.wav','.zip'),base.replace('https','http')])assert(!safeURL(bad,true));
const objects=extract({structuredContent:{
    task_id:'job-09', job_id:'job-10', workspace:{id:'workspace-98'},
    playlists:[{id:'p1',name:'Synthetic',clips:[{id:'c1'}]}],
    clip:{id:'clip-41',title:'Draft loop',job_id:'job-11'},
    results:[{id:'unknown'},{id:'track',audio_url:'https://cdn1.suno.ai/one.wav'}],
    data:{id:'pending',type:'job',audio_url:'https://cdn1.suno.ai/one.wav'},
    misc:[{id:'shared'},{song_id:'shared'}]
}});
assert.deepEqual(objects.ids.filter(v=>v.downloadable).map(v=>v.value).sort(),['c1','clip-41','shared','track']);
assert(objects.ids.some(v=>v.value==='job-09' && !v.downloadable));
assert(objects.ids.some(v=>v.value==='workspace-98' && !v.downloadable));
assert.equal(objects.ids.filter(v=>v.value==='shared').length,1);
console.log('PASS clip-only download shortcuts and copy-only IDs');
let used=[],printed=[];
global.fetch=async(url,opts)=>{
    assert.equal(String(url),'https://api.suno.com/mcp');
    if(opts.method==='GET'||!opts.body)return new Response(null,{status:405})
    const rpc=JSON.parse(opts.body);let result;
    if(rpc.method==='initialize')result={protocolVersion:rpc.params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'stub',version:'0'}};
    else if (rpc.method==='notifications/initialized')return new Response(null,{status:202});
    else if (rpc.method==='tools/list')result={tools:tools.slice(0,2)}
    else if (rpc.method==='tools/call'){used.push(rpc.params);result={content:[{type:'text',text:'test'}]}}
    else throw Error(rpc.method)
    return new Response(JSON.stringify({jsonrpc:'2.0',id:rpc.id,result}),{headers:{'Content-Type':'application/json'}})
};
const old=process.stdout.write.bind(process.stdout);process.stdout.write=s=>{printed.push(JSON.parse(s));return true};
(async()=>{
  await dispatch({cmd:'connect'});assert.equal(printed[0].tools.length,2);
  await assert.rejects(dispatch({cmd:'call',name:'sounds_create',args:{}}))
  await assert.rejects(dispatch({cmd:'call',name:'audio-settings',args:{},confirmed:true}))
  assert.equal(used.length,0)
  await dispatch({cmd:'call',name:'sounds_create',args:{description:'test'},confirmed:true});
  assert.equal(used.length,1);assert.equal(printed[1].output,'test');
  old('PASS SDK transport mock, tool discovery and schema mapping, URLs, confirmation and call\n');
})().catch(e=>{console.error(e);process.exitCode=1})
