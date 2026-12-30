'use strict';
const assert=require('node:assert/strict');
const http=require('node:http');
let callback;
http.createServer=f=>{callback=f;return{listening:true,once(){},listen(a,b,f){f()},address(){return {port:45678}},close(){this.listening=false},closeAllConnections(){}}};
const api='https://api.suno.com',issuer='https://auth.suno.com',requests=[];
let step=0, verified=false;
const old=process.stdout.write.bind(process.stdout);
process.stdout.write=s=>{
  const e=JSON.parse(s);
  if (e.event==='login'){
    const q=new URL(e.url);assert.equal(q.origin,issuer);assert(q.searchParams.get('state'));assert(q.searchParams.get('code_challenge'));assert.equal(q.searchParams.get('code_challenge_method'),'S256');
    const r={setHeader(){},writeHead(code){this.status=code},end(){}};
    callback({url:'/oauth/return?state=invalid&code=bad',headers:{host:'127.0.0.1:45678'},method:'GET'},r);assert.equal(r.status,400);
    callback({url:'/oauth/return?state='+encodeURIComponent(q.searchParams.get('state'))+'&code=test-only',headers:{host:'127.0.0.1:45678'},method:'GET'},r)
  } else if (e.event==='connected'){verified=true;assert.equal(e.tools[0].name,'library-list')}
  return true
};
const res=(json,status=200,headers={})=>new Response(JSON.stringify(json),{status,headers:{'Content-Type':'application/json',...headers}});
global.fetch=async(url,opts={})=>{
  const u=new URL(url);requests.push([u.origin,u.pathname]);
  if(u.pathname.includes('oauth-protected-resource'))return res({resource:api+'/mcp',authorization_servers:[issuer]});
  if(u.pathname.includes('oauth-authorization-server'))return res({issuer,authorization_endpoint:issuer+'/auth',token_endpoint:issuer+'/token',registration_endpoint:issuer+'/register',response_types_supported:['code'],grant_types_supported:['authorization_code','refresh_token'],code_challenge_methods_supported:['S256'],token_endpoint_auth_methods_supported:['none']});
  if(u.pathname==='/register'){return res({...JSON.parse(opts.body),client_id:'stub-client'},201)}
  if(u.pathname==='/token'){
    const p=new URLSearchParams(opts.body);assert.equal(p.get('code'),'test-only');assert(p.get('code_verifier'));step++;
    return res({access_token:'test-token',token_type:'Bearer',expires_in:3600})
  }
  if(u.pathname==='/mcp'){
    if(!step)return res({},401,{'WWW-Authenticate':'Bearer resource_metadata="'+api+'/.well-known/oauth-protected-resource/mcp"'});
    assert.equal(new Headers(opts.headers).get('authorization'),'Bearer test-token')
    if(opts.method==='GET')return new Response(null,{status:405});
    const msg=JSON.parse(opts.body)
    if(msg.method==='notifications/initialized')return new Response(null,{status:202})
    const result=msg.method==='initialize'?{protocolVersion:msg.params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'test',version:'1'}}:{tools:[{name:'library-list',inputSchema:{type:'object'}}]};
    return res({id:msg.id,jsonrpc:'2.0',result})
  }
  throw Error('unexpected test request')
}
const {dispatch}=require('../Dist/suno.cjs');
dispatch({cmd:'connect'}).then(()=>{assert(verified);old('PASS simulated MCP OAuth discovery, registration, PKCE, state check, callback and authenticated tools/list\n')}).catch(e=>{console.error(e,requests);process.exitCode=1})
