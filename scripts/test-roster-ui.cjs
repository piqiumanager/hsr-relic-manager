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
    cfg={...v,bagReady:false,roster:JSON.parse(localStorage.getItem('test-five-stars')||'null'),optimizationRoster:JSON.parse(localStorage.getItem('test-optimization')||'null')};
   }});
  });
  const data=JSON.parse(fs.readFileSync(path.join(root,'source/data.json'),'utf8'));
  let mode='idle',bag,stored=null,captureState='complete',captureStops=0,failStarting=false,savedBag=false;
  let loadoutRoster,loadoutStatusCalls=0,replacementReport,replacementRequests=0;
  const wearing={capturedAt:'2026-12-01T00:00:00.000Z',characters:[{id:'1511',name:'星神★阿哈'}],relics:[{_uid:'template',rarity:5,location:'1511',set_id:'133',slot:'Head',mainstat:'HP',substats:[{key:'SPD',value:2},{key:'DEF',value:19},{key:'CRIT Rate',value:2.9}],level:0,lock:false,discard:false}]};
  await page.route('**/api/**',async route=>{
   const endpoint=new URL(route.request().url()).pathname,body=()=>route.request().postDataJSON(),reply=json=>route.fulfill({json});
   if(endpoint==='/api/appearance')return route.continue();
   if(endpoint==='/api/capture/latest')return reply(savedBag?{state:'saved',ready:true,data:bag}:{state:'empty'});
   if(endpoint==='/api/capture/start'){calls.push({capture:true});return reply({state:'running',message:'请在列车登录页点击开始游戏。'});}
   if(endpoint==='/api/capture/status')return reply(captureState==='complete'?{state:'complete',captureId:'fixture',data:bag,ready:true}:{state:captureState,message:'模拟导出超时'});
   if(endpoint==='/api/capture/stop'){captureStops++;captureState='stopped';return reply({state:'stopped',message:'已停止等待。'});}
   if(endpoint==='/api/roster'&&route.request().method()==='POST'){
    const ids=body().ids;
    assert.ok(ids.every(id=>data.charNames[id]?.rarity===5&&data.profiles[id]));
    calls.push({ids});
    stored={source:'manual',state:ids.length?'complete':'empty',complete:!!ids.length,characters:ids.map(id=>({id,name:data.charNames[id].name})),digest:'fixture'};
    return reply(stored);
   }
   if(endpoint==='/api/roster/discard'){
    const ids=body().ids;
    assert.ok(ids.every(id=>stored.characters.some(character=>character.id===id)));
    stored={...stored,discardIds:ids};
    return reply(stored);
   }
   if(endpoint==='/api/roster/optimization'){
    const ids=body().ids;
    assert.deepEqual(ids.sort(),['1217b1','1301','1511']);
    return reply({ids});
   }
   if(endpoint==='/api/loadout/roster'){loadoutRoster=body();return reply(loadoutRoster);}
   if(endpoint==='/api/loadout/baseline')return reply(wearing);
   if(endpoint==='/api/loadout/inventory')return reply(bag);
   if(endpoint==='/api/loadout/wearing'&&route.request().method()==='POST')return reply(body());
   if(endpoint==='/api/loadout/run')return reply(replacementReport??{baseline:wearing,enhanced:[],state:'complete',scanComplete:true});
   if(endpoint==='/api/loadout/mark-replaced'){
    const request=body();
    assert.equal(request.jobId,replacementReport.jobId);
    assert.equal(request.pairs.length,1);
    assert.equal(request.pairs[0].oldId,'original');
    assert.equal(request.pairs[0].newIndex,0);
    assert.ok(request.pairs[0].oldScore<request.pairs[0].newScore);
    if(++replacementRequests===1)return route.fulfill({status:400,json:{error:'请先点击「快速读取背包」获取新穿戴。'}});
    mode='replacement';
    return reply({kind:'live',state:'starting',replacementMark:true,targets:1});
   }
   if(endpoint==='/api/live/start'){
    const request=body();
    assert.equal(request.settings.scope,'owned');
    calls.push(request);
    assert.equal(request.previewOnly,false,'Backpack reading must not launch screen OCR');
    mode=request.loadout?'loadout':failStarting?'boot-failure':'live';
    return reply({kind:'live',state:'starting'});
   }
   if(endpoint==='/api/marker/status'){
    if(mode==='replacement'){
     replacementReport.confirmed=[{oldId:'original',newIndex:0}];
     replacementReport.maxed.replaced=1;
     return reply({kind:'live',state:'complete',replacementMark:true,marked:1,message:'换下的 +15 已标记 1 件。'});
    }
    if(mode==='loadout'){
     loadoutStatusCalls++;
     if(loadoutStatusCalls===1)return route.fulfill({status:503,json:{error:'本机服务正在重启'}});
     if(loadoutStatusCalls===2)return reply({kind:'live',state:'recovering',loadout:true,upgrade:true});
     return reply({kind:'live',state:'complete',loadout:true,upgrade:true,scanComplete:true,message:'操作完成。'});
    }
    return reply(mode==='idle'?{state:'idle'}:mode==='boot-failure'?{kind:'live',state:'failed',message:'模拟启动错误'}:{kind:'live',state:'complete',message:'操作完成。'});
   }
   if(endpoint==='/api/live/snapshot'){
    assert.notEqual(mode,'replacement','Replacement scan does not overwrite the bag export');
    return reply(mode==='boot-failure'?{state:'partial',ready:true,data:{relics:[]}}:{state:'empty',ready:true});
   }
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
  assert.equal(await page.locator('#captureBtn').innerText(),'快速读取背包');
  captureState='running';
  await page.locator('#captureBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='等待进入游戏');
  await page.locator('#stopBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已停止'&&!document.getElementById('captureBtn').disabled);
  assert.equal(captureStops,1);
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  captureState='failed';
  await page.locator('#captureBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='背包读取失败');
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  captureState='complete';
  await page.locator('#captureBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已完成'&&!document.getElementById('markBtn').disabled);
  assert.ok(await page.evaluate(()=>RelicDesk.result.rows.every(row=>row.scores.every(score=>['1003','1303'].includes(score.id)))));
  assert.equal(calls.filter(x=>x.capture).length,3);
  assert.equal(calls.filter(x=>x.previewOnly!==undefined).length,0);
  failStarting=true;
  await page.locator('#markBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='标记失败'&&!document.getElementById('markBtn').disabled);
  assert.equal(await page.locator('#total').innerText(),'3');
  assert.equal(await page.locator('#scored').innerText(),'3');
  assert.match(await page.locator('#status').innerText(),/模拟启动错误/);
  failStarting=false;
  mode='idle';
  savedBag=true;
  await page.reload();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='上次背包'&&!document.getElementById('markBtn').disabled);
  assert.equal(await page.locator('#scored').innerText(),'3');
  assert.match(await page.locator('#status').innerText(),/核对当前游戏账号/);
  await page.locator('#upgradeModeBtn').click();
  await page.locator('#markBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已完成'&&!document.getElementById('markBtn').disabled);
  assert.ok(calls.some(x=>x.upgrade===true&&x.previewOnly===false));
  assert.equal(calls.filter(x=>x.capture).length,3,'Reopening with a saved export does not launch Reliquary again');
  await page.locator('#rosterBtn').click();
  await page.locator('#rosterForm input[value="1511"]').check();
  await page.locator('#rosterForm input[value="1506"]').check();
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>RelicDesk.roster?.characters.length===4&&!document.getElementById('discardModeBtn').disabled);
  await page.locator('#discardModeBtn').click();
  await page.locator('#rosterSummaryBtn').click();
  assert.equal(await page.locator('#dialogTitle').innerText(),'弃置角色');
  assert.equal(await page.locator('#rosterForm input[type=checkbox]').count(),4);
  await page.locator('#clearDiscard').click();
  assert.equal(await page.locator('#saveRosterBtn').isDisabled(),true);
  assert.equal(await page.getByRole('button',{name:'勾选欢愉'}).count(),0);
  await page.locator('#rosterForm input[value="1511"]').check();
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>RelicDesk.result?.profileCount===1);
  assert.match(await page.locator('#rosterSummaryBtn').innerText(),/弃置角色 · 已选 1 位/);
  assert.ok(await page.evaluate(()=>RelicDesk.result.rows.every(row=>row.scores.every(score=>score.id==='1511'))));
  assert.equal(stored.characters.length,4);
  await page.evaluate(roster=>localStorage.setItem('test-five-stars',JSON.stringify(roster)),stored);
  mode='idle';
  await page.reload();
  await page.waitForFunction(()=>RelicDesk.result?.profileCount===1);
  await page.locator('#upgradeModeBtn').click();
  await page.waitForFunction(()=>RelicDesk.result?.profileCount===4);
  await page.locator('#rosterBtn').click();
  const checkedIds=await page.locator('#rosterForm input:checked').evaluateAll(inputs=>inputs.map(input=>input.value));
  for(const id of checkedIds)await page.locator('#rosterForm input[value="'+id+'"]').uncheck();
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>RelicDesk.roster===null);
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  await page.evaluate(()=>localStorage.removeItem('test-five-stars'));
  await page.locator('#optimizeModeBtn').click();
  assert.equal(await page.locator('#markBtn').isDisabled(),true);
  await page.locator('#rosterSummaryBtn').click();
  assert.equal(await page.locator('#dialogTitle').innerText(),'选择评分角色');
  assert.equal(await page.locator('#rosterForm input:checked').count(),0);
  await page.locator('#rosterSearch').fill('加拉赫');
  await page.locator('#rosterForm input[value="1301"]').check();
  await page.locator('#rosterSearch').clear();
  await page.locator('#rosterForm input[value="1217b1"]').check();
  await page.locator('#rosterForm input[value="1511"]').check();
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>RelicDesk.result?.profileCount===3&&!document.getElementById('markBtn').disabled);
  assert.ok(await page.evaluate(()=>RelicDesk.result.rows.every(row=>row.scores.every(score=>['1217b1','1301','1511'].includes(score.id)))));
  await page.locator('#markBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已完成'&&!document.getElementById('markBtn').disabled);
  assert.ok(calls.some(x=>x.optimize===true&&x.upgrade===true));
  await page.evaluate(()=>localStorage.setItem('test-optimization',JSON.stringify({ids:['1217b1','1301','1511']})));
  mode='idle';
  await page.reload();
  await page.locator('#optimizeModeBtn').click();
  await page.waitForFunction(()=>RelicDesk.result?.profileCount===3);
  await page.locator('#rosterSummaryBtn').click();
  assert.equal(await page.locator('#rosterForm input:checked').count(),3);
  await page.locator('#closeDialog').click();
  await page.locator('#loadoutModeBtn').click();
  await page.locator('#rosterSummaryBtn').click();
  await page.locator('#loadoutFile').setInputFiles({name:'team.json',mimeType:'application/json',buffer:Buffer.from('{"ids":["1511","1506"]}')});
  await page.waitForFunction(()=>document.getElementById('rosterPicked').textContent==='已选 2 位');
  await page.locator('#saveRosterBtn').click();
  await page.waitForFunction(()=>!document.getElementById('loadoutBaselineBtn').disabled);
  assert.deepEqual(loadoutRoster.ids,['1511','1506']);
  await page.locator('#loadoutBaselineBtn').click();
  await page.waitForFunction(()=>document.getElementById('dialogTitle').textContent==='穿戴记录');
  assert.match(await page.locator('#dialogBody').innerText(),/共 1 件/);
  await page.locator('#closeDialog').click();
  await page.locator('#loadoutPlanBtn').click();
  await page.waitForFunction(()=>document.getElementById('dialogTitle').textContent==='配队方案');
  assert.match(await page.locator('#dialogBody').innerText(),/可直接换上的 \+15/);
  await page.locator('#closeDialog').click();
  await page.locator('#markBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='正在恢复'&&document.getElementById('markBtn').disabled);
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='已完成'&&!document.getElementById('markBtn').disabled);
  assert.ok(calls.some(x=>x.loadout&&x.upgrade));
  await page.waitForFunction(()=>document.getElementById('dialogTitle').textContent.includes('新 +15'));
  assert.match(await page.locator('#dialogBody').innerText(),/全背包已核对/);
  assert.match(await page.locator('#dialogBody').innerText(),/可替换 0 件/);
  await page.locator('#closeDialog').click();
  const slot={rarity:5,set_id:'115',slot:'Head',level:15,mainstat:'HP',mainstat_value:705,lock:false,discard:false};
  const stats=entries=>entries.map(([key,value])=>({key,value}));
  const original={...slot,_uid:'original',location:'1501',substats:stats([['ATK',55],['SPD',6],['CRIT DMG',5.1],['DEF',16]])};
  const final={...slot,_uid:'trained',location:'',substats:stats([['ATK%',4.3],['ATK',21],['CRIT Rate',16.2],['CRIT DMG',12.9]])};
  replacementReport={
   jobId:'live-20261205-010203-deadbeef',reportCompletedAt:'2026-12-05T02:00:00Z',state:'complete',scanComplete:true,
   baseline:{...wearing,characters:[{id:'1501',name:'火花'}],relics:[original]},
   maxed:{locked:1,waiting:2,replaced:0,legacy:0,unknown:0},lockedMaxed:1,enhanced:[final],verifiedStages:[{from:12,to:15}],confirmed:[],
  };
  await page.locator('#loadoutReportBtn').click();
  await page.locator('#markReplacedBtn').click();
  await page.waitForFunction(()=>document.getElementById('replacementError')?.textContent.includes('快速读取背包'));
  await page.locator('#markReplacedBtn').click();
  await page.waitForFunction(()=>document.getElementById('dialogBody').textContent.includes('旧件已标记'));
  assert.match(await page.locator('#dialogBody').innerText(),/已弃置 1 · 待更好的 \+15 2 · 已加锁 1/);
  assert.equal(await page.locator('#markReplacedBtn').count(),0);
  assert.equal(replacementRequests,2);
  replacementReport=null;mode='idle';
  await page.locator('#closeDialog').click();
  const march7={schema_version:1,exported_at:wearing.capturedAt,characters:[{
   name:'星神★阿哈',path:'欢愉',relics:{pieces:[{slot:'头部',level:0,set:data.sets['133'].name,
    main_stat:{stat:'hp',value:112,percent:false},sub_stats:[{stat:'spd',value:2,percent:false},{stat:'def',value:19,percent:false},{stat:'crit_rate',value:2.9,percent:true}]}]},
  }]};
  const beforeImport=calls.length;
  await page.locator('#loadoutWearingFile').setInputFiles({name:'characters.json',mimeType:'application/json',buffer:Buffer.from(JSON.stringify(march7))});
  await page.waitForFunction(()=>document.getElementById('dialogTitle').textContent==='穿戴记录');
  assert.match(await page.locator('#dialogBody').innerText(),/三月七穿戴/);
  await page.locator('#closeDialog').click();
  await page.locator('#markBtn').click();
  await page.waitForFunction(()=>document.getElementById('phase').textContent==='无法开始');
  assert.equal(calls.length,beforeImport,'An incomplete wearing export blocks the live operation before it can start');
  mode='idle';
  await page.reload();
  await page.waitForFunction(()=>!!globalThis.RelicDesk);
  await page.locator('#loadoutModeBtn').click();
  assert.equal(await page.locator('#loadoutImportBtn').isEnabled(),true,'March 7 import is available before choosing roles');
  await page.locator('#loadoutWearingFile').setInputFiles({name:'characters.json',mimeType:'application/json',buffer:Buffer.from(JSON.stringify(march7))});
  await page.waitForFunction(()=>document.getElementById('dialogTitle').textContent==='选择配队角色');
  assert.match(await page.locator('#status').innerText(),/三月七穿戴已导入/);
  assert.deepEqual(errors,[]);
  console.log('Manual roster and optimization UI passed: full supported catalog, exact mixed selection, persistence, and selected-only scoring. Game input: 0.');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
