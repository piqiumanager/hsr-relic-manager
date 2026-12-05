globalThis.LiveFlow=(()=>{
 'use strict';
 async function inspect(request,options={}){
  const C=HSRCore,U=UpgradeFlow,r=globalThis.NumericOcr?await NumericOcr.resolve(request.observation,options):request.observation;if(!r||r.rarity!==5)throw Error('未确认五星遗器');
  const main=C.MainStatsValues[r.mainstat]?.[5];if(!main||!C.PartsMainStats[r.slot]?.includes(r.mainstat)||!Number.isInteger(r.level)||r.level<0||r.level>15)throw Error('主属性或等级不符合游戏规则');
  const actual=main.base+main.increment*r.level,display=s=>['HP','ATK','DEF','SPD'].includes(s)?Math.floor(actual+1e-5):Math.floor(actual*10+1e-5)/10;
  if(!Number.isFinite(r.mainstat_value)||Math.abs(r.mainstat_value-display(r.mainstat))>.011)throw Error('主属性数值与强化等级不一致');
  U.validateRollBudget(r);
  const variants=['low','high'].map(bound=>({...r,_uid:request.relicId,mainstat_value:actual,substats:r.substats.map(s=>({...s,value:U.possibleValues(s.key,s.value,r.level)[bound]})),preview_substats:(r.preview_substats||[]).map(s=>({...s,value:U.possibleValues(s.key,s.value,0)[bound]}))}));
  return {observation:r,variants};
 }
 async function score(request,settings,options={}){
  const E=RelicEngine;
  const {observation:r,variants}=await inspect(request,options);
  if(request.inventoryOnly===true)return {requestId:request.requestId,action:'keep',verified:true,observation:r,raw:variants[1],reason:'已读取遗器属性'};
  const imported=E.parse({source:'当前游戏画面',relics:[variants[1]],characters:request.characters||[]});
  const includeEquipped=request.optimize!==true&&request.allowEquippedDiscard===true&&r.location==='live-equipped';
  const cfg=request.optimize===true
   ?E.optimizationSettings((request.characters||[]).map(c=>c.id))
   :E.cleanupSettings({...settings,...(request.requireOwned?{scope:'owned'}:{})},{includeEquipped});
  if(cfg.scope==='owned'&&!imported.owned.length)throw Error('请先在账号角色中完整读取当前账号，不能使用全部角色代替。');
  const upper=await E.analyze(imported,cfg),lower=await E.analyze(E.parse({...imported.root,relics:[variants[0]]}),cfg),row=upper.rows[0];
  if(!row||row.scoringIssues.length||(r.level<15&&!cfg.optimize&&!row.scores.length))throw Error('当前属性未通过评分校验');
  const metric=r.level===15?'current':'average',value=row.best?.[metric];
  const lowScore=lower.rows[0]?.best;
  const answer={requestId:request.requestId,targetCharacterId:row.best?.id,action:row.status==='discard'?'markDiscard':row.status==='review'?'skip':'keep',verified:true,averagePotential:row.best?.average,currentScore:row.best?.current,averageLower:lowScore?.average,currentLower:lowScore?.current,observation:r,raw:variants[1],row:{...row,scoreBounds:{lower:lowScore,upper:row.best}},reason:row.reasons.join('；'),equippedLow:!!r.location&&r.location!=='live-protected-footer'&&value<80};
  answer.unlockFirst=r.lock===true&&answer.action==='markDiscard';
  if(answer.unlockFirst)answer.reason=(r.level===15?'当前分':'平均满级潜力')+'低于 80，解锁后标记弃置';
  if(r.discard===true)answer.reason='已标记弃置';
  else if(typeof r.lock!=='boolean')answer.reason='锁定状态不明，跳过';
  else if(r.location!==''&&!includeEquipped)answer.reason='装备状态不符合标记条件，跳过';
  else if(r.discard!==false)answer.reason='弃置状态不明，跳过';
  if(typeof r.lock!=='boolean'||(r.location!==''&&!includeEquipped)||r.discard!==false){answer.action='skip';answer.unlockFirst=false;}
  answer.universalProtected=!!row.universalProtection;if(answer.universalProtected&&value<80){answer.reason=row.universalProtection.reason;}
  if(r.level===15&&r.discard===false){
   answer.action='keep';
   answer.unlockFirst=false;
   answer.reason=r.lock===true?'+15 已加锁':'待更好的 +15';
   if(request.allowLockHighMaxed===true&&r.lock===false&&['','live-equipped'].includes(r.location)){
    const usable=lower.rows[0]?.scores.filter(s=>s.mainRecommended&&s.current>80).sort((a,b)=>b.current-a.current)[0];
    const sameRole=upper.rows[0]?.scores.find(s=>s.id===usable?.id);
    if(usable&&sameRole?.current>=usable.current){
     answer.action='lockMaxed';
     answer.targetCharacterId=usable.id;
     answer.currentLower=usable.current;
     answer.currentScore=sameRole.current;
     answer.reason='+15 可用且超过 80 分，准备加锁';
    }
   }
  }
  if(cfg.optimize&&r.level<15&&answer.action==='keep'&&value>=80&&!(lowScore?.[metric]>=80)){
   answer.action='skip';
   answer.reason='显示精度不足，评分范围跨过 80，待复核';
   answer.row.status='review';
   answer.row.reasons=[...answer.row.reasons,answer.reason];
   answer.raw={...answer.raw,markReview:answer.reason};
  }
  if(request.upgrade===true&&r.location===''&&answer.action==='keep'&&r.level<15&&!(answer.universalProtected&&value<80)){
   if(lower.rows[0]?.best?.average>=80){answer.action='enhance';answer.unlockFirst=r.lock===true;answer.targetLevel=Math.min(15,(Math.floor(r.level/3)+1)*3);answer.reason=(answer.unlockFirst?'平均满级潜力达到 80，解锁后强化至 +':'平均满级潜力达到 80，强化至 +')+answer.targetLevel;}
   else{answer.action='skip';answer.reason='隐藏小数导致评分跨过 80，保留并跳过';}
  }
  if(request.loadout===true){
   if(!options.loadout)throw Error('当前任务缺少开始时的配装记录。');
   return LoadoutFlow.adjust(answer,E.parse({relics:[variants[0]]}).relics[0],options.loadout);
  }
  return answer;
 }
 return{score};
})();
