// The browser can only use mocked game actions.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {chromium}=require(process.env.HSR_PLAYWRIGHT_MODULE||'playwright');
const root=path.resolve(__dirname,'..'),origin=process.env.HSR_TEST_ORIGIN||'http://127.0.0.1:3258';
const screenshots=process.env.HSR_TEST_SCREENSHOT_DIR||path.join(root,'docs');
fs.mkdirSync(screenshots,{recursive:true});
(async()=>{
 const browser=await chromium.launch({headless:true,...(process.env.HSR_CHROME?{executablePath:process.env.HSR_CHROME}:{})});
 try{
  const page=await browser.newPage({viewport:{width:1000,height:740}}),calls=[],errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.addInitScript(()=>{
   let cfg;
   Object.defineProperty(globalThis,'LOCAL_CONFIG',{configurable:true,get:()=>cfg,set:v=>{
    cfg={...v,bagReady:false,roster:JSON.parse(localStorage.getItem('test-five-stars')||'null')};
   }});
  });
  const data=JSON.parse(fs.readFileSync(path.join(root,'source/data.json'),'utf8'));
  let mode='idle',bag,stored=null;
  await page.route('**/api/**',async route=>{
   const endpoint=new URL(route.request().url()).pathname,body=()=>route.request().postDataJSON(),reply=json=>route.fulfill({json});
   if(endpoint==='/api/appearance')return route.continue();
   if(endpoint==='/api/capture/latest')return reply({state:'empty'});
   if(endpoint==='/api/roster'&&route.request().method()==='POST'){
    const ids=body().ids;
    assert.ok(ids.every(id=>data.charNames[id]?.rarity===5&&data.profiles[id]));
    calls.push({ids});
    stored={source:'manual',state:ids.length?'complete':'empty',complete:!!ids.length,characters:ids.map(id=>({id,name:data.charNames[id].name})),digest:'fixture'};
    return reply(stored);
   }
   if(endpoint==='/api/live/start'){
    const request=body();
    assert.equal(request.settings.scope,'owned');
    calls.push(request);
    mode=request.previewOnly?'bag':'live';
    return reply({kind:'live',state:'starting'});
   }
   if(endpoint==='/api/marker/status')return reply(mode==='idle'?{state:'idle'}:{kind:'live',state:'complete',preview:mode==='bag',message:'读取完成。'});
   if(endpoint==='/api/live/snapshot')return reply(mode==='bag'?{state:'complete',data:bag,ready:true}:{state:'empty',ready:true});
   throw Error('Unmocked endpoint: '+endpoint);
  });
  await page.goto(origin);
  await page.waitForFunction(()=>!!globalThis.RelicDesk);
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  await page.locator('#rosterBtn').click();
  const numberOfFiveStars=Object.entries(data.charNames).filter(([id,c])=>/^\d+$/.test(id)&&c.rarity===5&&data.profiles[id]).length;
  assert.equal(await page.locator('#rosterForm input[type=checkbox]').count(),numberOfFiveStars);
  assert.equal(await page.locator('#rosterForm input:checked').count(),0);
  assert.equal(await page.locator('.roster-avatar').count(),numberOfFiveStars);
  assert.ok(await page.locator('.roster-avatar').first().evaluate(async avatar=>{
   const url=getComputedStyle(avatar).backgroundImage.slice(5,-2),img=new Image();img.src=url;await img.decode();return img.naturalWidth>0&&url.startsWith(location.origin);
  }));
  await page.locator('#rosterSearch').fill('不存在');
  assert.equal(await page.locator('#rosterNoResults').isVisible(),true);
  await page.locator('#rosterSearch').fill('姬子');
  await page.locator('.roster-option').filter({has:page.locator('input[value="1003"]')}).locator('.roster-avatar').click();
  assert.equal(await page.locator('#rosterForm input[value="1003"]').isChecked(),true);
  await page.locator('#rosterSearch').fill('阮·梅');
  await page.locator('#rosterForm input[value="1303"]').check();
  assert.equal(await page.locator('#rosterPicked').innerText(),'已选 2 位');
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>RelicDesk.roster?.characters.length===2);
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  assert.ok(calls[0].ids.includes('1003')&&calls[0].ids.includes('1303'));
  await page.evaluate(roster=>localStorage.setItem('test-five-stars',JSON.stringify(roster)),stored);
  await page.reload();
  await page.waitForFunction(()=>RelicDesk.roster?.characters.length===2);
  await page.locator('#rosterBtn').click();
  assert.equal(await page.locator('#rosterForm input:checked').count(),2);
  await page.screenshot({path:path.join(screenshots,'roster.png')});
  await page.locator('#closeDialog').click();
  bag=await page.evaluate(()=>({source:'界面用例',relics:RelicEngine.demo().root.relics.slice(0,3)}));
  await page.locator('#captureBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已完成'&&!document.getElementById('markBtn').disabled);
  assert.ok(await page.evaluate(()=>RelicDesk.result.rows.every(row=>row.scores.every(score=>['1003','1303'].includes(score.id)))));
  await page.locator('#upgradeModeBtn').click();
  await page.locator('#markBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已完成'&&!document.getElementById('markBtn').disabled);
  assert.ok(calls.some(x=>x.upgrade===true&&x.previewOnly===false));
  await page.locator('#rosterBtn').click();
  await page.locator('#rosterForm input[value="1003"]').uncheck();
  await page.locator('#rosterForm input[value="1303"]').uncheck();
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>RelicDesk.roster===null);
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  assert.deepEqual(errors,[]);
  console.log('Manual roster UI passed: full five-star catalog, search, exact selection, persistence, read-before-start and owned-only scoring. Game input: 0.');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
