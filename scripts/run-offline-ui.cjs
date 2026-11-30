// Static loopback fixture host: this process has no game worker or native input code.
const fs=require('node:fs'),path=require('node:path'),http=require('node:http'),{spawn}=require('node:child_process');
const root=path.resolve(__dirname,'..'),scratch=path.join(root,'work','offline-ui-'+Date.now()),data=JSON.parse(fs.readFileSync(path.join(root,'source/data.json'),'utf8'));
fs.mkdirSync(scratch,{recursive:true});
const characters=Object.entries(data.charNames).filter(([id,c])=>/^\d+$/.test(id)&&c.rarity===5&&data.profiles[id]).map(([id,c])=>({id,name:c.name,level:80,path:'示例'}));
const roster={state:'complete',complete:true,source:'game-character-ocr',accountUid:'900000001',characters,visitedCount:characters.length,digest:'offline-ui-synthetic'};
let appearance={opacity:.82,lastBackground:''};
const mime={'.js':'text/javascript','.html':'text/html; charset=utf-8','.css':'text/css','.json':'application/json','.webp':'image/webp','.png':'image/png','.jpg':'image/jpeg','.wasm':'application/wasm'};
const server=http.createServer(async(req,res)=>{
 try{
  const p=new URL(req.url,'http://127.0.0.1').pathname,reply=(status,value)=>{res.writeHead(status,{'Content-Type':'application/json'});res.end(JSON.stringify(value));};
  if(p==='/api/appearance'){
   if(req.method==='POST'){let body='';for await(const chunk of req){body+=chunk;if(body.length>4096)return reply(413,{error:'Too large'});}appearance=JSON.parse(body);}
   return reply(200,appearance);
  }
  if(req.method==='GET'&&p==='/api/roster')return reply(200,roster);
  if(req.method==='GET'&&p==='/api/health')return reply(200,{version:JSON.parse(fs.readFileSync(path.join(root,'package.json'),'utf8')).version});
  if(p.startsWith('/api/'))return reply(403,{error:'Offline fixture host blocks all game-action endpoints'});
  if(req.method!=='GET')return reply(405,{error:'GET only'});
  if(p==='/'){
   const config={token:'0'.repeat(32),appearance,roster};
   const html=fs.readFileSync(path.join(root,'星铁遗器整理助手.html'),'utf8').replace('<head>','<head><script>globalThis.LOCAL_CONFIG='+JSON.stringify(config)+';</script>');
   res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});return res.end(html);
  }
  const asset=p.startsWith('/ocr/')?'/source'+p:p;
  const file=path.resolve(root,'.'+decodeURIComponent(asset));
  if(!file.startsWith(root+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return reply(404,{error:'Not found'});
  res.writeHead(200,{'Content-Type':mime[path.extname(file)]||'application/octet-stream'});fs.createReadStream(file).pipe(res);
 }catch(e){res.writeHead(500);res.end(String(e.message));}
});
const records=[];
(async()=>{
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const env={...process.env,HSR_TEST_ORIGIN:'http://127.0.0.1:'+server.address().port,HSR_TEST_SCREENSHOT_DIR:scratch};
 for(const name of ['test-roster-ui.cjs','test-live-ui.cjs','test-upgrade-ui.cjs']){
  const start=Date.now(),code=await new Promise((resolve,reject)=>{const p=spawn(process.execPath,[path.join(__dirname,name)],{cwd:root,env,windowsHide:true,stdio:'inherit'});p.on('error',reject);p.on('exit',resolve);});
  records.push({name,passed:code===0,durationMs:Date.now()-start});if(code!==0)throw Error('Failed '+name);
 }
 console.log('Offline UI suites passed: 3; static fixture host cannot launch game workers or send game input.');
})().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>{fs.writeFileSync(path.join(root,'work/offline-ui-results.json'),JSON.stringify({at:new Date().toISOString(),gameInput:0,checks:records},null,2));server.close();});
