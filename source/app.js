(() => {
 'use strict';const E=RelicEngine,$=id=>document.getElementById(id),esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 let rosterSelection=globalThis.LOCAL_CONFIG?.roster,roster=AccountRoster.valid(rosterSelection),bagReady=globalThis.LOCAL_CONFIG?.bagReady===true,imported=null,result=null,settings=AccountRoster.settings(),busy=false,running=false,watching=false,upgradePlan=null,stopping=false,startPending=false,capturingFast=false,markedInRun=null,lastLivePass=null,scoreAbort=new AbortController(),stopError='';const answeredScores=new Set();
 try{const saved=JSON.parse(localStorage.getItem('hsr-relic-settings-v1')||'null');if(saved)settings=AccountRoster.settings({...settings,...saved});}catch{}
 let optimizationIds=globalThis.LOCAL_CONFIG?.optimizationRoster?.ids??[];
 let loadoutIds=globalThis.LOCAL_CONFIG?.loadoutRoster?.ids??[];
 let hasMarch7Wearing=globalThis.LOCAL_CONFIG?.hasMarch7Wearing===true,march7Wearing=null;
 let loadoutContext=null;
 const decisionName=r=>r.discarded===true?(r.enhance===15?'已标记 · 核对替换报告':'已标记弃置'):r.enhance===15?(r.discarded!==false||r.locked===null?'状态待复核':r.locked?'已加锁':'待更好的 +15'):r.universalProtection?'通用高速保留':names[E.status(r)];
 const names={keep:'高分保留',upgrade:'高潜力胚子',discard:'待标记弃置',review:'受保护 / 数据异常'};
 function message(text,phase){$('status').textContent=text;if(phase)$('phase').textContent=phase;}
 async function api(route,body){if(!globalThis.LOCAL_CONFIG)throw Error('请通过 EXE 打开工具。离线页面可导入 JSON 查看评分。');const bounded=['marker/status','marker/stop','live/decision','loadout/run'].includes(route);const r=await fetch('/api/'+route,{method:body===undefined?'GET':'POST',headers:{'X-Relic-Token':LOCAL_CONFIG.token,'Content-Type':'application/json'},...(bounded?{signal:AbortSignal.timeout(12000)}:{}),...(body===undefined?{}:{body:JSON.stringify(body)})});const data=await r.json();if(!r.ok||data.error)throw Error(data.error||'本机服务未响应');return data;}
 function plan(){try{return $('mode').value==='upgrade'?UpgradeFlow.buildPlan(result,imported):E.buildMarkPlan(result,imported);}catch{return null;}}
 const isDiscardMode=()=>$('mode').value==='discard';
 const isOptimizationMode=()=>$('mode').value==='optimize';
 const isLoadoutMode=()=>$('mode').value==='loadout';
 const canScore=()=>isLoadoutMode()?loadoutIds.length>0:isOptimizationMode()?optimizationIds.length>0:!!roster;
 const chooseRolesMessage=()=>isLoadoutMode()?'请先选择配队角色。':isOptimizationMode()?'请先选择评分角色。':'请先勾选角色。';
 const hasDiscardSelection=()=>Array.isArray(roster?.discardIds);
 const discardCount=()=>AccountRoster.discardCharacters(roster).length;
 function controls(){
  document.querySelector('.app').dataset.running=String(running);
  const loadout=isLoadoutMode(),optimizing=isOptimizationMode(),upgrading=!isDiscardMode(),locked=busy||running||watching;
  const scopeMissing=!upgrading&&discardCount()===0;
  $('ruleChips').innerHTML=upgrading?'<span>每次强化 +3</span><span>平均潜力 ≥80</span><span>四星及以下材料</span>':'<span>潜力 &lt;80 弃置</span><span>+15 高分加锁</span><span>低分自动解锁</span>';
  $('markBtn').textContent=loadout?'开始配队遗器升级':optimizing?'开始自动筛选强化':upgrading?'开始强化并弃置':'开始筛选并标记';
  $('taskTitle').textContent=loadout?'配队遗器升级':optimizing?'自动筛选强化':upgrading?'遗器强化':'遗器清理';
  for(const [id,mode]of [['discardModeBtn','discard'],['upgradeModeBtn','upgrade'],['optimizeModeBtn','optimize'],['loadoutModeBtn','loadout']]){
   const active=$('mode').value===mode;
   $(id).classList.toggle('selected',active);$(id).setAttribute('aria-pressed',String(active));$(id).disabled=locked;
  }
  $('rosterSummaryBtn').textContent=loadout?'选择配队角色'+(loadoutIds.length?' · 已选 '+loadoutIds.length+' 位':''):optimizing?'选择评分角色'+(optimizationIds.length?' · 已选 '+optimizationIds.length+' 位':''):!roster?'勾选已有的五星角色':upgrading?'已勾选五星 '+roster.characters.length+' 位':scopeMissing?'勾选弃置角色':'弃置角色 · '+(hasDiscardSelection()?'已选 ':'全部 ')+discardCount()+' 位';
  $('rulesSummary').textContent=loadout?'对照现役，逐档重评。完成后查看替换建议。':'未满级低于 80 标记弃置 · 可用 +15 超过 80 加锁';
  $('loadoutTools').hidden=!loadout;
  $('loadoutBaselineBtn').disabled=locked||!loadoutIds.length;
  $('loadoutImportBtn').disabled=locked;
  $('loadoutPlanBtn').disabled=locked||!loadoutIds.length;
  $('loadoutReportBtn').disabled=locked;
  $('captureBtn').disabled=locked||!globalThis.LOCAL_CONFIG;
  $('markBtn').disabled=locked||!canScore()||scopeMissing||!bagReady;
  $('markBtn').title=!canScore()?chooseRolesMessage():scopeMissing?'先勾选弃置角色':!bagReady?'先读取背包':'';
  $('stopBtn').disabled=!running||stopping;
  for(const id of ['settingsBtn','importBtn','demoBtn','mode','rosterBtn','rosterSummaryBtn','maxedWarningBtn','equippedWarningBtn','unfinishedWarningBtn','universalWarningBtn'])$(id).disabled=locked;
  $('detailsBtn').disabled=!result||locked;
 }
 function unfinishedRows(){if(isLoadoutMode()||!imported?.root.metadata?.upgradeRequested)return[];return(result?.rows||[]).filter(r=>!r.universalProtection&&r.discarded!==true&&(!r.owner||r.owner==='live-protected-footer')&&r.enhance<15);}
 function showUnfinished(){const rows=unfinishedRows();dialog('未完成处理的遗器',`<p class="dialog-note">以下项目尚未完成。解决材料不足、识别或停止问题后，可重新运行强化并弃置；未完整遍历的背包还可能有未检查项目。</p><div class="table-wrap"><table><thead><tr><th>遗器</th><th>等级</th><th>判断分数</th></tr></thead><tbody>${rows.map(r=>`<tr><td>${esc(r.setName)} · ${esc(E.PARTS[r.part])}</td><td>+${r.enhance}</td><td>${Number.isFinite(r.best?.[r.enhance===15?'current':'average'])?r.best[r.enhance===15?'current':'average'].toFixed(1):'未评分'}</td></tr>`).join('')}</tbody></table></div>`);}
 function equippedLowRows(){return(result?.rows||[]).filter(r=>r.owner&&r.owner!=='live-protected-footer'&&Number.isFinite(r.best?.[r.enhance===15?'current':'average'])&&r.best[r.enhance===15?'current':'average']<80);}
 function maxedMarkedRows(){return(result?.rows||[]).filter(r=>r.enhance===15&&r.discarded===true);}
 function showEquippedWarning(){const rows=equippedLowRows();if(!rows.length)return;dialog('已装备的低分遗器',`<p class="dialog-note">先按替换报告换装，再复核并标记换下的旧件。</p><div class="table-wrap"><table><thead><tr><th>遗器</th><th>等级</th><th>判断分数</th><th>状态</th></tr></thead><tbody>${rows.map(r=>`<tr><td>${esc(r.setName)} · ${esc(E.PARTS[r.part])}</td><td>+${r.enhance}</td><td>${r.best[r.enhance===15?'current':'average'].toFixed(1)} · ${r.enhance===15?'当前分':'平均潜力'}</td><td>${r.enhance===15?'保留':'待复核'}</td></tr>`).join('')}</tbody></table></div>`);}
 function render(){const protectedRows=(result?.rows||[]).filter(r=>r.universalProtection);$('universalWarningBtn').hidden=!protectedRows.length;$('universalWarningBtn').textContent='通用高速保护 '+protectedRows.length+' 件'+(protectedRows.some(r=>r.discarded)?' · 含已弃置，请复核':' · 查看');const count=roster?.characters.length||0;$('rosterCount').textContent=count?String(count):'未勾选';const unfinished=unfinishedRows();$('unfinishedWarningBtn').hidden=!unfinished.length;$('unfinishedWarningBtn').textContent='未完成处理 '+unfinished.length+' 件 · 查看';const eq=equippedLowRows();$('equippedWarningBtn').hidden=!eq.length;$('equippedWarningBtn').textContent='已装备低分 '+eq.length+' 件 · 查看提醒';
  const maxed=maxedMarkedRows();$('maxedWarningBtn').hidden=!maxed.length;$('maxedWarningBtn').textContent='+15 已有弃置标记 '+maxed.length+' 件 · 查看';
  const rows=result?.rows||[],d=result?.diagnostics;const counts={keep:0,upgrade:0,discard:0,review:0};for(const r of rows)counts[E.status(r)]++;
  for(const [id,val]of Object.entries({total:result?rows.length:imported?imported.root.relics.filter(r=>r.rarity===5).length:'—',scored:d?.scored??'—',kept:result?counts.keep+counts.upgrade:'—',low:result?(markedInRun??rows.filter(r=>r.discarded===true).length):'—'}))$(id).textContent=val;
  if(!d){$('coverage').textContent='';$('coverage').classList.remove('warning');}if(d){const unknown=d.unscored+(imported?.root.metadata?.unrecognized||0);$('coverage').textContent=`受保护 ${d.protected} 件 · 无评分 ${unknown} 件${imported?.root.metadata?.partial?' · 部分背包':''}${imported?.root.metadata?.pending?' · 待复核 '+imported.root.metadata.pending+' 件':''}${d.unscored?' · '+Object.entries(d.issues).map(([k,v])=>k+' '+v).join('；'):''}`;$('coverage').classList.toggle('warning',unknown>0);}
  $('rulesSummary').textContent=`${'已有'}五星 · 未满级看平均潜力，+15 看当前分 · 低于 80 标记，含已装备。`;controls();
 }
 async function assessBag(){
  if(isLoadoutMode()){
   if(!loadoutIds.length)return null;
   const actualIds=new Map(imported.owned.map(id=>[id.replace(/b1$/,''),id]));
   return E.analyze(imported,E.optimizationSettings(loadoutIds.map(id=>actualIds.get(id.replace(/b1$/,''))||id)),p=>$('progress').value=p);
  }
  if(isOptimizationMode()){
   if(!optimizationIds.length)return null;
   return E.analyze(imported,E.optimizationSettings(optimizationIds),p=>$('progress').value=p);
  }
  const discard=isDiscardMode()&&hasDiscardSelection();
  if(discard&&!discardCount())return null;
  const scoringBag=imported.isDemo?imported:AccountRoster.bind(imported,roster,{discard});
  const scoringSettings=imported.isDemo&&!roster?E.cleanupSettings({...settings,scope:'all'}):AccountRoster.settings(settings,{protectEquipped:discard});
  return E.analyze(scoringBag,scoringSettings,p=>$('progress').value=p);
 }
 async function analyze(){
  if(!imported)return;
  busy=true;controls();message('正在按所选角色评分…','正在评分');
  try{result=await assessBag();}
  catch(e){result=null;throw e;}
  finally{busy=false;render();}
 }
 async function loadFile(file){if(!file)return;if(file.size>45*1024*1024)throw Error('文件请控制在 45 MB 内。');markedInRun=null;const next=E.parse(await file.text());if(next.session)throw Error('请导入原始背包 JSON。');imported=next;result=null;render();if(!canScore()){message('背包已导入。'+chooseRolesMessage(),'背包已导入');return;}await analyze();message(result?'背包已导入并评分。':'背包已导入，请勾选弃置角色。',result?'评分完成':'背包已导入');}

 function focusGame(){globalThis.chrome?.webview?.postMessage('focus-game');}
 async function startLive(preview,upgrade=false,optimize=false,loadout=false){if(busy||running||watching)return;if(!preview){if(!canScore()){showRoster(loadout?'loadout':optimize?'optimize':'account');return;}if(!upgrade&&!discardCount()){showRoster('discard');return;}if(!bagReady){message('请先读取背包。','准备就绪');return;}}else bagReady=false;running=true;stopping=false;startPending=true;markedInRun=preview?null:0;answeredScores.clear();lastLivePass=null;loadoutContext=null;scoreAbort=new AbortController();stopError='';if(preview){imported=null;result=null;}render();try{if(loadout&&hasMarch7Wearing&&!wearingMatches(await getMarch7Baseline(),await api('loadout/baseline')))throw Error('三月七穿戴与背包快照不一致。请更新穿戴和背包后再开始。');focusGame();await new Promise(r=>setTimeout(r,150));if(stopping){startPending=false;running=false;message('已停止。','已停止');controls();return;}await api('live/start',{settings,previewOnly:preview,upgrade,...(optimize?{optimize:true}:{}),...(loadout?{loadout:true}:{})});startPending=false;if(stopping)await api('marker/stop',{});message(stopping?'正在停止…':preview?'正在读取背包。':upgrade?'逐件评分，每次强化 +3 后重新判断，低于 80 标记弃置。':'开始筛选并标记，未满级看平均潜力，核实可用的 +15 超过 80 分加锁。','正在读取');watch();}catch(e){startPending=false;running=false;message(e.message,'无法开始');controls();}}
 async function capture(){
  if(busy||running||watching)return;
  const previouslyReady=bagReady;
  capturingFast=running=startPending=true;
  stopping=false;stopError='';
  $('progress').value=0;
  message('正在启动 Reliquary…','读取背包');
  controls();
  try{
   const started=await api('capture/start',{});
   startPending=false;bagReady=false;
   if(stopping)await api('capture/stop',{});
   else message(started.message,'等待进入游戏');
   for(;;){
    const status=await api('capture/status');
    if(status.state==='complete'){
     imported=E.parse(status.data);
     imported.captureId=status.captureId;
     bagReady=status.ready===true;
     markedInRun=null;
     result=null;
     running=false;
     if(canScore())await analyze();
     $('progress').value=1;
     message(!canScore()?'背包已读取。'+chooseRolesMessage():!result?'背包已读取，请勾选弃置角色。':bagReady?'背包已读取并评分。':'背包已评分。此次导出缺少账号 UID，请重新读取后再开始标记。','已完成');
     return;
    }
    if(status.state==='stopped'){
     bagReady=previouslyReady;
     message('已停止等待。','已停止');
     return;
    }
    if(status.state!=='running')throw Error(status.message||'Reliquary 没有返回背包。');
    await new Promise(r=>setTimeout(r,500));
   }
  }catch(e){bagReady=previouslyReady;message(e.message,'背包读取失败');}
  finally{capturingFast=running=startPending=stopping=false;render();}
 }
 async function liveScore(s){if(stopping||scoreAbort.signal.aborted)return;const q=s.request;if(!q||answeredScores.has(q.requestId))return;if(!q.inventoryOnly&&(q.pass??0)!==lastLivePass){lastLivePass=q.pass??0;imported=E.parse({source:'当前游戏画面',relics:[],characters:q.characters||[]});result={rows:[],diagnostics:{scored:0,total:0,protected:0,unscored:0,issues:{}},settings};}if(q.loadout&&!loadoutContext)loadoutContext=LoadoutFlow.prepare((await api('loadout/run')).baseline);let a;try{a=await LiveFlow.score(q,settings,{signal:scoreAbort.signal,loadout:loadoutContext});}catch(e){a={requestId:q.requestId,action:e.fatal?'stop':'skip',verified:false,raw:{_uid:q.relicId,rarity:0},reason:e.message};}
 if(stopping||scoreAbort.signal.aborted)return;if(q.intent&&q.intent!=='score'&&q.intent!=='upgrade-after'){a={requestId:a.requestId,targetCharacterId:a.targetCharacterId,action:a.action,verified:a.verified,averagePotential:a.averagePotential,currentScore:a.currentScore,averageLower:a.averageLower,currentLower:a.currentLower,unlockFirst:a.unlockFirst,targetLevel:a.targetLevel,observation:a.observation,reason:a.reason};}await api('live/decision',a);answeredScores.add(q.requestId);if(q.replacementMark)return;if(q.inventoryOnly){if(a.raw?.rarity===5){imported??=E.parse({source:'当前游戏画面',relics:[]});imported.root.relics.push(a.raw);}render();return;}if(q.intent&&q.intent!=='score'&&q.intent!=='upgrade-after')return;if(!imported||!result){imported=E.parse({source:'当前游戏画面',relics:[],characters:q.characters||[]});result={rows:[],diagnostics:{scored:0,total:0,protected:0,unscored:0,issues:{}},settings};}const prior=imported.root.relics.findIndex(r=>r._uid===q.relicId);if(prior>=0)imported.root.relics[prior]=a.raw;else imported.root.relics.push(a.raw);const ri=result.rows.findIndex(r=>r.id===q.relicId);if(a.row){if(ri>=0)result.rows[ri]=a.row;else result.rows.push(a.row);}else if(ri>=0)result.rows.splice(ri,1);result.diagnostics.scored=result.rows.filter(r=>r.scores.length).length;result.diagnostics.protected=result.rows.filter(r=>r.status==='review').length;result.diagnostics.unscored=imported.root.relics.filter(r=>r.rarity!==5).length;result.diagnostics.total=imported.root.relics.length;render();}
 function drawMarker(s){if(s.kind==='live'&&s.preview!==true&&Number.isFinite(s.marked)){markedInRun=s.marked;$('low').textContent=s.marked;}running=['starting','running','awaitingScore','recovering'].includes(s.state);message(s.message||'正在标记…',running?(s.state==='recovering'?'正在恢复':s.kind==='live'?(s.replacementMark?'正在核实换下的 +15':s.preview?(s.inventoryOnly?'正在读取背包':'只读评分'):s.upgrade?'正在逐次强化':'正在筛选并标记'):'正在强化'):({complete:'已完成',partial:s.scanComplete?'已检查 · 待复核':s.upgrade?'未全部完成':'部分未识别',stopped:'已停止',failed:s.preview?'背包读取失败':s.kind==='upgrade'||s.upgrade?'强化失败':'标记失败'}[s.state]||'准备就绪'));if(running&&scoreAbort.signal.aborted)message(stopError?'停止请求未确认，请重试停止或按 F8。'+stopError:'正在停止…','正在停止');if(s.scanned&&s.inventoryCount)$('progress').value=Math.min(1,s.scanned/s.inventoryCount);if(!running)$('progress').value=s.scanComplete||s.state==='complete'?1:0;controls();}
 async function scoreRequest(s){if(stopping||scoreAbort.signal.aborted)return;if(!s.request||answeredScores.has(s.request.requestId))return;if(!upgradePlan)upgradePlan=await api('upgrade/plan');let answer;try{answer=UpgradeFlow.scoreObservation(s.request,upgradePlan);}catch(e){answer={requestId:s.request.requestId,action:'stop',reason:e.message};}if(stopping||scoreAbort.signal.aborted)return;await api('upgrade/decision',answer);answeredScores.add(s.request.requestId);}
 async function watch(){if(watching)return;watching=true;let loadoutActive=isLoadoutMode()&&running;try{for(;;){const s=await api('marker/status');if(s.loadout===true&&['starting','running','awaitingScore','recovering'].includes(s.state))$('mode').value='loadout';drawMarker(s);loadoutActive=s.loadout===true&&running;if(running&&s.kind==='upgrade'&&s.request)await scoreRequest(s);if(running&&s.kind==='live'&&s.request)await liveScore(s);if(s.kind==='upgrade'&&!running&&!s.preview&&imported&&(s.confirmedSteps>0||s.marked>0)){imported.captureId=null;result=null;render();}if(!running){if(s.replacementMark){if(['complete','partial','stopped'].includes(s.state))await showLoadoutReport();break;}if(s.kind==='live'){const saved=await api('live/snapshot');bagReady=saved.ready===true;if(saved.data&&(saved.data.relics?.length||s.state==="complete")){imported=E.parse(saved.data);imported.captureId=saved.captureId;result=null;if(!canScore()){render();drawMarker({...s,message:(s.message||'背包已读取。')+' '+chooseRolesMessage()});break;}result=await assessBag();render();if(s.upgrade&&s.state==='complete'&&(saved.state==='partial'||imported.root.metadata?.partial||unfinishedRows().length))drawMarker({...s,state:'partial',message:'还有未完成或未检查的项目，请查看明细后重新运行。'});else drawMarker(s);}if(s.loadout&&['complete','partial','stopped'].includes(s.state))await showLoadoutReport();}break;}await new Promise(r=>setTimeout(r,s.kind==='live'?180:1000));}}catch(e){if(loadoutActive&&!stopping){running=true;message('正在重连本机服务，已核实的记录会保留。','正在恢复');setTimeout(watch,1500);return;}running=false;stopping=true;try{await api('marker/stop',{});}catch{}message(e.message,'操作中断');controls();}finally{watching=false;controls();}}
 async function mark(){return startLive(false,!isDiscardMode(),isOptimizationMode(),isLoadoutMode());}
 function dialog(title,html){$('dialogTitle').textContent=title;$('dialogBody').innerHTML=html;$('dialog').showModal();}
 function dateLabel(value){return value?new Date(value).toLocaleString('zh-CN',{hour12:false}):'时间未记录';}
 function pieceLabel(relic){
  return HSRData.pieceNames[relic.setId]?.[relic.part]||relic.setName;
 }
 function statLine(relic){
  const stats=[relic.main,...relic.substats];
  return stats.map(({stat,value})=>{
   const percent=!['SPD','HP','ATK','DEF'].includes(stat);
   const shown=Math.floor(value*(percent?10:1)+1e-5)/(percent?10:1);
   return esc(E.STAT_ZH[stat]||stat)+' '+shown+(percent?'%':'');
  }).join(' · ');
 }
 async function getMarch7Baseline(){
  if(!hasMarch7Wearing)return null;
  march7Wearing??=await api('loadout/wearing');
  return March7Loadout.parse(march7Wearing,loadoutIds);
 }
 function wearingMatches(march7,trusted){
  if(!march7)return true;
  const report=March7Loadout.compare(march7,trusted);
  return march7.issues.length===0&&report.mismatches.length===0&&report.matches===loadoutIds.length*6;
 }
 async function importMarch7Wearing(file){
  if(!file)return;
  if(file.size>2*1024*1024)throw Error('穿戴记录请控制在 2 MB 内。');
  let doc;
  const content=await file.text();
  try{doc=JSON.parse(content.replace(/^\uFEFF/,''));}
  catch{throw Error('文件无法读取，请选择三月七导出的 characters.json。');}
  March7Loadout.validateExport(doc);
  if(loadoutIds.length&&!March7Loadout.parse(doc,loadoutIds).relics.length)
   throw Error('没有读到所选角色的穿戴记录。');
  march7Wearing=await api('loadout/wearing',doc);
  hasMarch7Wearing=true;
  if(!loadoutIds.length){
   message('三月七穿戴已导入，请勾选配队角色。','穿戴已导入');
   showRoster('loadout');
   return;
  }
  await showLoadoutBaseline();
 }
 async function showLoadoutBaseline(){
  try{
   const march7=await getMarch7Baseline(),context=LoadoutFlow.prepare(march7??await api('loadout/baseline'));
   const rows=context.roles.flatMap(role=>role.worn.map(relic=>`<tr><td>${esc(role.name)}</td><td>${esc(E.PARTS[relic.part])}</td><td>${esc(pieceLabel(relic))} +${relic.enhance}<small>${statLine(relic)}</small></td></tr>`));
   const notices=(march7?.issues??[]).map(issue=>`<p class="dialog-note">${esc(issue)}</p>`).join('');
   dialog('穿戴记录',`<p class="dialog-note">${march7?'三月七穿戴':'背包'}记录于 ${esc(dateLabel(context.capturedAt))}，共 ${rows.length} 件五星遗器。</p>${notices}<div class="table-wrap"><table><thead><tr><th>角色</th><th>部位</th><th>现役遗器</th></tr></thead><tbody>${rows.join('')}</tbody></table></div>`);
  }catch(e){message(e.message,'穿戴记录不可用');}
 }
 async function showLoadoutPlan(){
  try{
   const [march7,baseline,archive]=await Promise.all([getMarch7Baseline(),api('loadout/baseline'),api('loadout/inventory')]);
   if(!wearingMatches(march7,baseline))throw Error('穿戴文件与背包快照不一致。请更新两份记录后再比较。');
   const plan=LoadoutFlow.plan(baseline,E.parse(archive));
   const table=(title,matches)=>`<h3>${title} · ${matches.length} 件</h3>${matches.length?`<div class="table-wrap"><table><thead><tr><th>角色</th><th>现役</th><th>候选</th><th>现役分 → 候选分</th></tr></thead><tbody>${matches.map(({role,old,relic,score})=>`<tr><td>${esc(role.name)}<small>${esc(E.PARTS[relic.part])}</small></td><td>${esc(pieceLabel(old.relic))} +${old.relic.enhance}<small>${statLine(old.relic)}</small></td><td>${esc(pieceLabel(relic))} +${relic.enhance}<small>${statLine(relic)}</small></td><td>${old.score.toFixed(1)} → ${score.toFixed(1)}</td></tr>`).join('')}</tbody></table></div>`:''}`;
   const source=march7?`三月七穿戴 ${esc(dateLabel(march7.capturedAt))} · 核对 ${march7.relics.length} 件。 `:'';
   dialog('配队方案',`<p class="dialog-note">${source}背包快照 ${esc(dateLabel(baseline.capturedAt))}。按勾选顺序分配，保留现役套装与关键属性。</p>${table('可直接换上的 +15',plan.spare)}${table('可强化候选 · 按平均满级潜力',plan.train)}`);
  }catch(e){message(e.message,'配队方案不可用');}
 }
 async function showLoadoutReport(){
  try{
   const run=await api('loadout/run');
   if(!run.baseline){dialog('替换建议','<p class="dialog-note">完成一次配队遗器升级后可查看建议。</p>');return;}
   const rows=LoadoutFlow.recommendations(run);
   const confirmed=new Map((run.confirmed??[]).map(pair=>[pair.oldId,pair.newIndex]));
   const pairs=rows.filter(({old,enhancedIndex})=>old.relic.enhance===15&&!E.universalProtection(old.relic)&&!confirmed.has(old.relic.id)&&[12,13,14].includes(run.verifiedStages?.[enhancedIndex]?.from)).map(({old,enhancedIndex,score})=>({oldId:old.relic.id,newIndex:enhancedIndex,oldScore:old.score,newScore:score}));
   const progress=run.scanComplete?'全背包已核对':'任务未完成 · 已确认的结果';
   const maxed=run.maxed;
   const counts=maxed?`<p class="dialog-note">+15 检查记录 · 换下后已弃置 ${maxed.replaced} · 待更好的 +15 ${maxed.waiting} · 已加锁 ${maxed.locked}（本轮自动加锁 ${run.lockedMaxed??0}）${maxed.legacy||maxed.unknown?` · 旧标记及状态不明待复核 ${maxed.legacy+maxed.unknown}`:''}</p>`:'';
   const summary=`<p class="dialog-note">${progress} · 原穿戴 ${esc(dateLabel(run.baseline.capturedAt))} · 新升 +15 可替换 ${rows.length} 件</p>${counts}`;
   const action=run.reportCompletedAt&&pairs.length&&!running?`<p class="dialog-note">按表换上新件并快速读取背包，再复核并标记换下的 +15。</p><button id="markReplacedBtn" class="primary">复核换装并标记</button><p id="replacementError" class="dialog-note" role="status"></p>`:'';
   const table=rows.map(({role,old,relic,score,gain,enhancedIndex})=>`<tr><td>${esc(role.name)}<small>${esc(E.PARTS[relic.part])}</small></td><td>${esc(pieceLabel(old.relic))} +${old.relic.enhance}<small>${statLine(old.relic)}</small></td><td>${esc(pieceLabel(relic))} +15<small>${statLine(relic)}</small></td><td>${old.score.toFixed(1)} → ${score.toFixed(1)}<small>+${gain.toFixed(1)} 分${confirmed.get(old.relic.id)===enhancedIndex?' · 旧件已标记':''}</small></td></tr>`);
   dialog('新 +15 遗器替换建议',summary+(rows.length?`${action}<div class="table-wrap"><table><thead><tr><th>角色</th><th>原遗器</th><th>新遗器</th><th>评分</th></tr></thead><tbody>${table.join('')}</tbody></table></div>`:'<p class="dialog-note">没有新强化到 +15 且符合替换条件的遗器。</p>'));
   const button=$('markReplacedBtn');
   if(button)button.onclick=async()=>{
    if(busy||running||watching)return;
    button.disabled=true;running=true;startPending=true;stopping=false;markedInRun=0;scoreAbort=new AbortController();answeredScores.clear();stopError='';controls();
    try{
     const job=await api('loadout/mark-replaced',{jobId:run.jobId,pairs});
     startPending=false;
     if(stopping)await api('marker/stop',{});
     $('dialog').close();
     message(`已核实 ${job.targets} 件可以标记${job.waiting?`，${job.waiting} 件继续保留`:''}。`,'正在标记');
     watch();
    }catch(e){
     running=false;startPending=false;button.disabled=false;
     if($('replacementError'))$('replacementError').textContent=e.message;
     controls();
    }
   };
  }catch(e){message(e.message,'替换建议读取失败');}
 }
 function details(){if(!result)return;dialog('遗器评分明细',`<div class="detail-tools"><input id="detailSearch" placeholder="搜索套装、角色、结果或原因"><button id="exportBtn">导出评分</button></div><div class="sort-tools" aria-label="评分排序"><button id="sort-current" class="selected">当前分 ↓</button><button id="sort-average">平均潜力</button><button id="sort-best">理论上限</button></div><p class="detail-summary">已评分 ${result.diagnostics.scored} / ${result.diagnostics.total} 件。受保护不等于没有评分。</p><div class="table-wrap"><table><thead><tr><th>遗器</th><th>适配角色</th><th>当前</th><th>平均潜力</th><th>上限</th><th>结果与原因</th></tr></thead><tbody id="detailRows"></tbody></table></div>`);
  let sortKey='current',sortDirection=-1;const draw=()=>{const q=$('detailSearch').value.trim();$('detailRows').innerHTML=result.rows.filter(r=>!q||[r.setName,r.best?.name,decisionName(r),...r.reasons].join(' ').includes(q)).sort((a,b)=>{const av=a.best?.[sortKey],bv=b.best?.[sortKey];return Number.isFinite(av)&&Number.isFinite(bv)?sortDirection*(av-bv):Number.isFinite(av)?-1:Number.isFinite(bv)?1:0;}).slice(0,3000).map(r=>`<tr><td>${esc(r.setName)}<small>${esc(E.PARTS[r.part])} +${r.enhance} · ${esc(E.STAT_ZH[r.main.stat]||r.main.stat)}</small></td><td>${esc(r.best?.name||'数据异常')}</td>${['current','average','best'].map(k=>'<td>'+(Number.isFinite(r.best?.[k])?r.best[k].toFixed(1):'—')+'</td>').join('')}<td>${esc(decisionName(r))}<small>${r.reasons.map(esc).join('；')}</small></td></tr>`).join('');};for(const [key,label]of [['current','当前分'],['average','平均潜力'],['best','理论上限']])$('sort-'+key).onclick=()=>{sortDirection=sortKey===key?-sortDirection:-1;sortKey=key;for(const [k,n]of [['current','当前分'],['average','平均潜力'],['best','理论上限']]){$('sort-'+k).classList.toggle('selected',k===sortKey);$('sort-'+k).textContent=n+(k===sortKey?(sortDirection<0?' ↓':' ↑'):'');}draw();document.querySelector('.table-wrap').scrollTop=0;};$('detailSearch').oninput=draw;draw();$('exportBtn').onclick=()=>{const a=document.createElement('a'),url=URL.createObjectURL(new Blob([JSON.stringify(E.exportResults(result,imported),null,2)],{type:'application/json'}));a.href=url;a.download='遗器评分结果.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),5000);};}

 function showRoster(kind='account'){
  const forDiscard=kind==='discard',forOptimization=kind==='optimize',forLoadout=kind==='loadout';
  const savedCharacters=forDiscard?AccountRoster.discardCharacters(roster):rosterSelection?.characters||[];
  const selected=new Set(forLoadout?loadoutIds:forOptimization?optimizationIds:savedCharacters.map(c=>String(c.id)));
  const owned=new Set(roster?.characters.map(c=>String(c.id)));
  const choices=forOptimization||forLoadout?AccountRoster.optimizationCatalog():AccountRoster.catalog().filter(c=>!forDiscard||owned.has(c.id));
  const portraits=globalThis.HSRRosterPortraits;
  const searchText=text=>text.normalize('NFKC').toLowerCase().replace(/[\s·•・‧∙.．★☆]/g,'');
  const prompt=forLoadout?'勾选角色，先勾选优先配装的角色':forOptimization?'勾选本次要配装的角色':forDiscard?'用勾选的角色判断背包遗器，已装备的低分件待复核。':'勾选已有的五星角色';
  const avatar=id=>{
   const position=portraits?.positions[id.replace(/b1$/,'')];
   return position?`<span class="roster-avatar" aria-hidden="true" style="background-size:${portraits.size};background-position:${position}"></span>`:'';
  };
  dialog(forLoadout?'选择配队角色':forOptimization?'选择评分角色':forDiscard?'弃置角色':'账号角色',`<form id="rosterForm"><div class="roster-heading"><strong>${prompt}</strong><span id="rosterPicked" aria-live="polite"></span></div>
   <input id="rosterSearch" type="search" placeholder="搜索角色" aria-label="搜索角色">
   ${kind!=='account'?'<div class="roster-quick-actions"><button type="button" id="clearDiscard">清空</button>'+(forLoadout?'<button type="button" id="loadoutImportBtn">导入配队名单</button><input type="file" id="loadoutFile" accept=".json" hidden>':'')+'</div>':''}
   <div class="roster-list">${choices.map(c=>`<label class="roster-person roster-option" data-name="${esc(searchText(c.name))}"><input type="checkbox" value="${esc(c.id)}"${selected.has(c.id)?' checked':''}>${avatar(c.id)}<span><strong>${esc(c.name)}</strong></span></label>`).join('')}</div>
   <p id="rosterNoResults" class="roster-empty" hidden>没有匹配的角色</p>
   <div class="roster-footer"><span id="rosterSaveError" role="status"></span><button id="saveRosterBtn" class="primary" type="submit">保存选择</button></div></form>`);
  const form=$('rosterForm'),options=[...form.querySelectorAll('.roster-option')],inputs=[...form.querySelectorAll('input[type=checkbox]')];
  const selectedIds=()=>forLoadout?[...selected]:inputs.filter(input=>input.checked).map(input=>input.value);
  const updateCount=()=>{
   const size=selectedIds().length;
   $('rosterPicked').textContent='已选 '+size+' 位';
   if(kind!=='account')$('saveRosterBtn').disabled=!size||busy||(forLoadout&&size>12);
  };
  form.addEventListener('change',event=>{
   if(forLoadout&&event.target.type==='checkbox'){
    if(event.target.checked)selected.add(event.target.value);
    else selected.delete(event.target.value);
   }
   updateCount();
  });
  if(kind!=='account'){
   $('clearDiscard').onclick=()=>{
    for(const input of inputs)input.checked=false;
    selected.clear();
    updateCount();
   };
  }
  if(forLoadout){
   $('loadoutImportBtn').onclick=()=>$('loadoutFile').click();
   $('loadoutFile').onchange=async event=>{
    const file=event.target.files[0];
    if(!file)return;
    const error=$('rosterSaveError');
    try{
     if(file.size>16000)throw Error('配队名单文件太大。');
     const {ids}=JSON.parse(await file.text());
     if(!Array.isArray(ids)||!ids.length||ids.length>12||new Set(ids.map(id=>String(id).replace(/b1$/,''))).size!==ids.length||ids.some(id=>!inputs.some(input=>input.value===id)))throw Error('配队名单应包含 1 至 12 位可评分角色。');
     selected.clear();
     for(const id of ids)selected.add(id);
     for(const input of inputs)input.checked=selected.has(input.value);
     error.textContent='';updateCount();
    }catch(e){error.textContent=e.message;}
    finally{event.target.value='';}
   };
  }
  $('rosterSearch').addEventListener('input',()=>{
   const query=searchText($('rosterSearch').value);
   let matches=0;
   for(const option of options){option.hidden=!option.dataset.name.includes(query);if(!option.hidden)matches++;}
   $('rosterNoResults').hidden=matches!==0;
  });
  form.addEventListener('submit',async event=>{
   event.preventDefault();
   if(busy||running||watching)return;
   const ids=selectedIds(),save=$('saveRosterBtn'),error=$('rosterSaveError');
   if(kind!=='account'&&!ids.length)return;
   busy=true;save.disabled=true;error.textContent='';controls();
   try{
    if(forLoadout){
     loadoutIds=(await api('loadout/roster',{ids})).ids;
    }else if(forOptimization){
     optimizationIds=(await api('roster/optimization',{ids})).ids;
    }else{
     rosterSelection=await api(forDiscard?'roster/discard':'roster',{ids});
     roster=AccountRoster.valid(rosterSelection);
    }
    markedInRun=null;
    result=null;
    if(imported?.isDemo)imported=null;
    $('dialog').close();
    render();
    if(canScore()&&imported){
     await analyze();
     message(result?'已按新选择重新评分。':'请重新勾选弃置角色。',result?'评分完成':'角色已保存');
    }
    else if(canScore())message(forLoadout?'配队角色已保存。':forOptimization?'评分角色已保存。':forDiscard?'弃置角色已保存。':'五星名单已保存，点击“读取背包”。','角色已保存');
    else message('已清空角色选择。','准备就绪');
   }catch(e){
    if($('dialog').open)error.textContent=e.message;
    else message(e.message,'评分失败');
   }finally{busy=false;save.disabled=false;updateCount();controls();}
  });
  updateCount();
 }
 function rules(){dialog('设置','<div class="settings"><p>自动筛选强化使用单独手选的评分角色名单。</p><p>风套速度鞋、副速度 ≥10 及仍可达到副速度 10 的未满级胚子受通用高速保护。</p><p>未满级看平均满级潜力，低于 80 标记弃置。确认可用且超过 80 分的 +15 自动加锁。原有 +15 在替换报告核实换装后才可标记。</p><p class="dialog-note">低分锁定件先解锁再标记。单独勾选弃置角色后，已装备的低分件待复核。每个强化节点重新评分，只消耗四星及以下遗器和经验材料。</p></div>');}
 $('universalWarningBtn').onclick=()=>{const rows=(result?.rows||[]).filter(r=>r.universalProtection);dialog('通用高速保护',`<p class="dialog-note">这些风套不会因角色低分被标记。未满级高速胚子保留待复核；已有弃置标记的请在分解前手动取消。</p><div class="table-wrap"><table><thead><tr><th>遗器</th><th>等级</th><th>原因</th><th>弃置状态</th></tr></thead><tbody>${rows.map(r=>'<tr><td>'+esc(r.setName)+' · '+esc(E.PARTS[r.part])+'</td><td>+'+r.enhance+'</td><td>'+esc(r.universalProtection.reason)+'</td><td>'+(r.discarded?'已弃置，请先取消':'未弃置')+'</td></tr>').join('')}</tbody></table></div>`);};
 $('rosterBtn').onclick=()=>showRoster();
 $('rosterSummaryBtn').onclick=()=>showRoster(isLoadoutMode()?'loadout':isOptimizationMode()?'optimize':isDiscardMode()&&roster?'discard':'account');
 $('loadoutBaselineBtn').onclick=showLoadoutBaseline;
 $('loadoutPlanBtn').onclick=showLoadoutPlan;
 $('loadoutImportBtn').onclick=()=>$('loadoutWearingFile').click();
 $('loadoutWearingFile').onchange=async e=>{try{await importMarch7Wearing(e.target.files[0]);}catch(error){message(error.message,'穿戴导入失败');}finally{e.target.value='';}};
 $('loadoutReportBtn').onclick=showLoadoutReport;
 $('maxedWarningBtn').onclick=()=>{
  const rows=maxedMarkedRows().map(relic=>`<tr><td>${esc(pieceLabel(relic))} +15</td><td>${esc(E.PARTS[relic.part])}</td><td>${statLine(relic)}</td></tr>`);
  dialog('+15 弃置标记',`<p class="dialog-note">请按替换报告核对。报告没有确认的 +15，请在游戏中取消标记。</p><div class="table-wrap"><table><thead><tr><th>遗器</th><th>部位</th><th>词条</th></tr></thead><tbody>${rows.join('')}</tbody></table></div>`);
 };
 async function changeMode(){
  controls();
  if(!imported)return;
  result=null;render();
  if(!canScore()){message(chooseRolesMessage(),'角色未选择');return;}
  try{
   await analyze();
   message(result?'已按所选角色更新评分。':'请重新勾选弃置角色。',result?'评分完成':'准备就绪');
  }catch(e){message(e.message,'评分失败');}
 }
 $('mode').onchange=changeMode;
 for(const [id,value]of [['discardModeBtn','discard'],['upgradeModeBtn','upgrade'],['optimizeModeBtn','optimize'],['loadoutModeBtn','loadout']])$(id).onclick=()=>{
  if($('mode').value===value)return;
  $('mode').value=value;
  return changeMode();
 };
 $('captureBtn').onclick=capture;$('markBtn').onclick=mark;
 $('stopBtn').onclick=async()=>{
  if(stopping)return;
  stopping=true;stopError='';scoreAbort.abort();controls();
  if(startPending){message('正在停止…');return;}
  const fast=capturingFast;
  try{
   const response=await api(fast?'capture/stop':'marker/stop',{});
   if(!fast||running&&capturingFast)message(response.message);
  }
  catch(e){
   stopping=false;stopError=e.message;
   message((capturingFast?'停止请求未确认，请重试。':'停止请求未确认，请重试停止或按 F8。')+e.message,'正在停止');
   controls();
  }
 };
 $('importBtn').onclick=()=>$('fileInput').click();$('fileInput').onchange=async e=>{try{await loadFile(e.target.files[0]);}catch(err){message(err.message,'导入失败');}finally{e.target.value='';}};
 $('demoBtn').onclick=async()=>{markedInRun=null;imported=E.demo();result=null;await analyze();message('这是示例背包，不是你的账号；示例不可用于游戏内标记。','示例评分');};$('equippedWarningBtn').onclick=showEquippedWarning;$('unfinishedWarningBtn').onclick=showUnfinished;$('detailsBtn').onclick=details;$('settingsBtn').onclick=rules;$('closeDialog').onclick=()=>$('dialog').close();
 globalThis.RelicDesk={get imported(){return imported;},get result(){return result;},get settings(){return settings;},get roster(){return roster;},loadFile,analyze,capture};globalThis.QuickFlow={start:capture};render();
 if(globalThis.LOCAL_CONFIG)(async()=>{
  try{
   const s=await api('marker/status');
   if(['running','starting','awaitingScore','recovering'].includes(s.state)&&!running){if(s.loadout)$('mode').value='loadout';else if(s.optimize)$('mode').value='optimize';else if(s.upgrade||s.kind==='upgrade')$('mode').value='upgrade';drawMarker(s);watch();return;}
   const saved=await api('capture/latest');
   if(saved.data&&!imported&&!busy&&!running){
    imported=E.parse(saved.data);
    bagReady=saved.ready===true;
    if(canScore())await analyze();
    render();
    const hint=bagReady?'已加载上次背包。开始时会核对当前游戏账号。':'已加载上次背包评分。请快速读取当前账号的背包后开始。';
    message(canScore()?hint:'已加载上次背包。'+chooseRolesMessage(),'上次背包');
   }
  }catch(e){if(!running)message(e.message,'准备就绪');}
 })();
})();
