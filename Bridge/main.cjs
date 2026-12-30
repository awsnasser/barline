'use strict';
// The SDK does OAuth discovery, registration, PKCE and protocol negotiation.
// No API keys, passwords, browser data, saved tokens, or external bridge service.
const {Client} = require('@modelcontextprotocol/sdk/client/index.js');
const {StreamableHTTPClientTransport} = require('@modelcontextprotocol/sdk/client/streamableHttp.js');
const {UnauthorizedError} = require('@modelcontextprotocol/sdk/client/auth.js');
const crypto=require('node:crypto'), http=require('node:http'), readline=require('node:readline');
const {createFlow}=require('./compose.cjs');
let generation=createFlow();
const {summary,selection}=require('./panel.cjs');
const endpoint=new URL('https://api.suno.com/mcp');
const choices={
  'account-me':'Account', 'account-usage':'Credits', 'library-list':'Library',
  'library-search':'Search library', 'sounds-create':'Create loop / sound',
  'audio-create':'Create music', 'audio-retrieve':'Check generation',
  'audio-wait':'Wait for audio', 'audio-download':'Download audio',
  'audio-analysis':'Analyse audio','audio-costs':'Check costs',
  'audio-stems-create':'Extract stems','audio-stems-retrieve':'Check stems',
  'audio-midi':'Convert to MIDI','audio-extensions-create':'Extend clip',
  'workspaces-list':'Workspaces','playlists-list':'Playlists'
};
const normal = n => String(n).toLowerCase().replace(/[_.]/g,'-').replace(/^suno-/, '');
function safeURL(s,download=false) {
  try {
    const u = new URL(s);
    return u.protocol==='https:' && !u.username && !u.password && (!u.port || u.port==='443') &&
           ((download && u.hostname==='suno-data-uploads.s3.amazonaws.com' && /^\/studio\/uploads\/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\.(?:wav|mp3|m4a)$/i.test(u.pathname)) || u.hostname==='suno.com'||u.hostname.endsWith('.suno.com')||u.hostname==='suno.ai'||u.hostname.endsWith('.suno.ai'));
  } catch {return false}
}
function send(event,body={}) {process.stdout.write(JSON.stringify({event,...body})+'\n')}
function schemaFields(schema) {
  const fields=[];
  for(const [key,value] of Object.entries(schema.properties||{})){
    const spec=(value.anyOf||value.oneOf||[value]).find(x=>x.type!=='null')||value;
    const type=Array.isArray(spec.type)?spec.type.find(t=>t!=='null'):spec.type;
    if(!key || ['constructor','__proto__','prototype'].includes(key)) continue;
    const item={key,required:(schema.required||[]).includes(key),kind:type||'json',
      help:String(value.description||spec.description||'').slice(0,550),
      options:(spec.enum||[]).map(String), value:''};
    if (value.default!=null) item.value = typeof value.default==='string'?value.default:JSON.stringify(value.default);
    fields.push(item);
  }
  return fields.sort((a,b)=>Number(b.required)-Number(a.required))
}
function expose(tools){
  return tools.filter(t=>Object.hasOwn(choices,normal(t.name))).map(t=>({name:t.name,
    label:choices[normal(t.name)], help:String(t.description||'').slice(0,650),
    fields:schemaFields(t.inputSchema||{}), schema:JSON.stringify(t.inputSchema||{},null,2)}))
}
function extract(result){
  const items=(result.content||[]).map(i=>i.type==='text'?i.text:i.type==='resource_link'?i.uri:'').filter(Boolean)
  const structured=result.structuredContent;
  // Parse JSON before finding URLs. Signed URLs often have escaped separators.
  const texts=items.map(s=>{try{return JSON.stringify(JSON.parse(s))}catch{return s}});
  let output=(structured?JSON.stringify(structured,null,2)+'\n':'')+texts.join('\n');
  const urls=new Set();
  function collect(raw) {
    if(urls.size>=60)return;
    const url=raw.replace(/[,.]$/,'');
    if(safeURL(url,true))urls.add(url);
  }
  // Keep signed parameters only in the internal download target.
  output=output.replace(/https:\/\/[^\s"<>\\\]]+/gi,s=>{
    collect(s);
    return s.split(/[?#]/,1)[0];
  });
  const links=Array.from(urls);
  // A job, task, playlist or workspace can have a UUID too. Permit copying
  // all IDs but only pre-fill downloads from an explicitly identified clip.
  const byID=new Map();
  function walk(o,depth=0,context='') {
    if(!o||typeof o!=='object'||depth>9||byID.size>=80)return;
    if(Array.isArray(o)) return o.forEach(i=>walk(i,depth+1,context));
    const parentIsClip=/^(?:clips?|songs?|audios?|audio_?clips?)$/i.test(context);
    const explicitType=/^(?:clip|song|audio|audio_clip)$/i.test(o.type||o.kind||'');
    const hasAudio=typeof o.audio_url==='string' || typeof o.audioUrl==='string' ||
      (typeof o.song_url==='string' && o.song_url.startsWith('https://suno.com/song/'));
    const nonAudio=/^(?:jobs?|tasks?|workspaces?|playlists?|users?|profiles?|accounts?)$/i;
    const supportsDownload=!nonAudio.test(context) && !nonAudio.test(o.type||o.kind||'') &&
      (parentIsClip || explicitType || hasAudio);
    for (const [k,v] of Object.entries(o)) {
      if(byID.size>=80)break;
      if (/^(?:clip_?id|song_?id|audio_?id|id|task_?id|job_?id)$/i.test(k) && typeof v==='string' && v.trim() && v.length<150) {
        const downloadable=/^(?:clip|song|audio)_?id$/i.test(k) || (k.toLowerCase()==='id' && supportsDownload);
        const label=String(o.title||o.name||(k==='id' && context?context:k)).slice(0,80);
        if(!byID.has(v) || (downloadable && !byID.get(v).downloadable))
          byID.set(v,{label,value:v,downloadable});
      }
      if(typeof v==='object')walk(v,depth+1,k)
    }
  }
  walk(structured);
  for(const s of items) {try {walk(JSON.parse(s))} catch {}}
  const ids=Array.from(byID.values()).sort((a,b)=>Number(b.downloadable)-Number(a.downloadable));
  return {output:output.slice(0,65000)||'No text was returned. Check your Suno library.', links, ids, failed:!!result.isError}

}
let client, transport, offered=[], pending=false;
async function connect(){
  let state=crypto.randomBytes(32).toString('hex'), clientInfo, token, verifier, authorizeURL, settle;
  const accepted=new Promise(resolve=>{settle=resolve});
  const local=http.createServer((req,res)=>{
    res.setHeader('Cache-Control','no-store'); res.setHeader('Content-Type','text/plain; charset=utf-8');
    let url;
    try {url=new URL(req.url,'http://127.0.0.1')} catch {res.writeHead(400);res.end();return}
    if(req.method!=='GET'||req.headers.host!=='127.0.0.1:'+local.address().port||url.pathname!=='/oauth/return'||url.searchParams.get('state')!==state){
      res.writeHead(400);res.end('Invalid return.');return;
    }
    const code=url.searchParams.get('code');
    res.end(code?'Return to Barline to finish connecting.':'Connection cancelled. You can close this tab.');
    settle(code||null)
  });
  await new Promise((ok,fail)=>{local.once('error',fail);local.listen(0,'127.0.0.1',ok)});
  const redirectUrl='http://127.0.0.1:'+local.address().port+'/oauth/return';
  const authProvider={
    redirectUrl, clientMetadata:{client_name:process.platform==='win32'?'Barline for Windows':'Barline for macOS',redirect_uris:[redirectUrl],
      grant_types:['authorization_code','refresh_token'],response_types:['code'],token_endpoint_auth_method:'none'},
    state:()=>state,clientInformation:()=>clientInfo,saveClientInformation:i=>{clientInfo=i},
    tokens:()=>token, saveTokens:t=>{token=t},saveCodeVerifier:v=>{verifier=v},codeVerifier:()=>verifier,
    invalidateCredentials:scope=>{if(['all','tokens'].includes(scope))token=undefined;if(['all','client'].includes(scope))clientInfo=undefined;if(['all','verifier'].includes(scope))verifier=undefined},
    redirectToAuthorization:u=>{
      if(!safeURL(u.href))throw Error('Unexpected login domain. Please use the official Suno Studio export instead.');
      if(!local.listening)throw Error('Session expired. Disconnect and connect again.');
      authorizeURL=u.href;send('login',{url:authorizeURL})
    }
  };
  let limit;
  const make=()=>{
    client=new Client({name:'barline',version:'0.3.0'},{capabilities:{}});
    transport=new StreamableHTTPClientTransport(endpoint,{authProvider,
      fetch:async(url,opts)=>fetch(url,{...opts,signal:opts?.signal?AbortSignal.any([opts.signal,AbortSignal.timeout(180000)]):AbortSignal.timeout(180000)})});
  };
  try{
    make();
    try {await client.connect(transport)} catch(e) {
      if(!authorizeURL && !(e instanceof UnauthorizedError))throw e;
      if(!authorizeURL)throw Error('Suno did not offer OAuth authorisation to this client.');
      const code=await Promise.race([accepted,new Promise(r=>{limit=setTimeout(()=>r(null),180000)})]);
      if(!code)throw Error('Sign-in was cancelled or timed out.');
      await transport.finishAuth(code);
      await transport.close().catch(()=>{});
      make();
      await client.connect(transport)
    }
  } finally {clearTimeout(limit); local.close();local.closeAllConnections()}
  let tools=[],cursor;
  for(let i=0;i<12;i++){
    const page=await client.listTools(cursor?{cursor}:{}); tools.push(...page.tools);
    cursor=page.nextCursor;if(!cursor)break
  }
  generation=createFlow();
  offered=expose(tools);
  if(!offered.length)throw Error('Suno returned no recognised audio tools. Use Studio WAV import.');
  send('connected',{tools:offered})
}
async function invoke(tool,args,observe){
  const result=await client.callTool({name:tool.name,arguments:args},undefined,{timeout:180000});
  const data={...extract(result),action:normal(tool.name),...summary(result,normal(tool.name),safeURL)};
  if(observe)observe(result,data);
  return data;
}
async function dispatch(req){
  if(pending)throw Error('Wait for the current request.');
  pending=true;
  try {
    if(req.cmd==='connect')return await connect();
    if(client && req.cmd==='overview'){
      const stats={},prices=[],notes=[];
      for(const key of ['account-me','account-usage','audio-costs']){
        const tool=offered.find(t=>normal(t.name)===key);
        if(!tool||tool.fields.some(f=>f.required&&!f.value))continue;
        try{
          const item=await invoke(tool,{});
          if(!item.failed){
            for(const [field,value]of Object.entries(item.stats))if(stats[field]===undefined)stats[field]=value;
            prices.push(...item.prices);
            if(key==='audio-costs')notes.push(item.output.slice(0,12000))
          }
        }catch{notes.push('Could not refresh '+key+'.')}
      }
      return send('overview',{stats,prices,output:notes.join('\n')})
    }
    if(client && req.cmd==='library'){
      let query=String(req.query||'').trim();
      const t=offered.find(t=>normal(t.name)===(query?'library-search':'library-list'));
      if(!t)throw Error('This account did not expose the requested library action.');
      const args={};
      for(const f of t.fields){
        if(['query','text','q','search','search_query'].includes(f.key)&&query)args[f.key]=query;
        if(['limit','page_size'].includes(f.key))args[f.key]=20;
        if(['cursor','next_cursor'].includes(f.key)&&req.cursor)args[f.key]=req.cursor;
      }
      return send('result',await invoke(t,args))
    }
    if(client && req.cmd==='compose')return send('review',generation.prepare(offered,req.range));
    if(client && req.cmd==='cancel-review'){generation.cancel(req);return send('cancelled')}
    if(client && req.cmd==='generate'){
      const {tool,args}=generation.take(req);
      let canCheck=false;
      const data=await invoke(tool,args,(raw,item)=>{canCheck=generation.record(raw,item,offered,false)});
      return send('result',{...data,generated:true,canCheck});
    }
    if(client && req.cmd==='check'){
      const plan=generation.check(offered);
      if(!plan)throw Error('Refresh your Library to see the latest results.');
      const raw={content:[],structuredContent:[]},tracks=new Map(),parts=[];
      for(const args of plan.requests){
        const response=await invoke(plan.tool,args,result=>{
          raw.content.push(...(result.content||[]));
          if(result.structuredContent)raw.structuredContent.push(result.structuredContent);
        });
        parts.push(response);
        for(const row of response.tracks)tracks.set(row.id,row);
      }
      const data={...parts[0],failed:parts.some(r=>r.failed),tracks:[...tracks.values()],output:parts.map(r=>r.output).join('\n').slice(0,65000)};
      return send('result',{...data,generated:true,canCheck:generation.record(raw,data,offered,true)});
    }
    if(client && req.cmd==='draft'){
      const t=offered.find(t=>normal(t.name)==='sounds-create');
      if(!t)throw Error('Create loop is unavailable for this account.');
      return send('draft',{action:t.name,output:JSON.stringify(selection(t,req.range),null,2)})
    }
    if(req.cmd!=='call'||!client||!offered.some(t=>t.name===req.name)||req.confirmed!==true)throw Error('Unavailable or unconfirmed action.');
    if(!req.args||typeof req.args!=='object'||Array.isArray(req.args))throw Error('Provide a JSON object.');
    send('result',await invoke(offered.find(t=>t.name===req.name),req.args))
  } finally {pending=false}
}
if(require.main===module){
  const lines=readline.createInterface({input:process.stdin,crlfDelay:Infinity});
  lines.on('line',line=>Promise.resolve().then(()=>dispatch(JSON.parse(line))).catch(err=>{
    const message=String(err.message||err).replace(/https?:\/\/[^\s]+/g,'[URL]').slice(0,450);
    send('error',{message:message==='fetch failed'?'Suno MCP could not be reached. Check your network or use Studio WAV import.':message})
  }));
  lines.on('close',()=>process.exit(0));
}
module.exports={expose,extract,dispatch,safeURL,summary,selection};
