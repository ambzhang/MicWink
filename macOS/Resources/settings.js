'use strict';
const $=id=>document.getElementById(id),call=(op,extra={})=>window.webkit.messageHandlers.native.postMessage({op,...extra});
const keys='asrEngine mode cliPath llmURL llmModel llmBody llmPath asrURL asrModel asrFormat asrBody asrPath modelField fileField llmHeaders asrHeaders'.split(' ');
let selected='',doc=null,tab='minutes',list=[],busy=[],playing='',refreshEpoch=0;
const feedback=s=>{$('error').textContent=s||''},guard=fn=>async(...args)=>{feedback('');try{await fn(...args)}catch(e){feedback(e.message||String(e))}};
function switchPair(a,b,first){$(a).setAttribute('aria-pressed',String(first));$(b).setAttribute('aria-pressed',String(!first))}
function modelUI(){
 settingsChoices.sync();
 const minutesMode=$('mode').selectedOptions[0];
 const usesCLI=minutesMode?.value==='cli';
 $('modeHelp').textContent=minutesMode?.dataset.help||'';
 $('cli').hidden=!usesCLI;
 $('llmApi').hidden=usesCLI;
 $('apiAsr').hidden=$('asrEngine').value!=='api';
 $('localAsr').hidden=$('asrEngine').value!=='local'&&$('asrEngine').value!=='paraformer';
 $('multi').hidden=$('asrFormat').value!=='multipart';
 $('jsonASR').hidden=!$('multi').hidden;
}
let cliArguments=[], invalidArguments=null, savedForm=null;
function cfg(){
 const form=Object.fromEntries(keys.map(k=>[k,$(k).value]));
 form.cliArgs=invalidArguments ?? JSON.stringify(cliArguments);
 for(const id of ['llmClear','asrClear'])form[id]=$(id).checked;
 for(const service of ['llm','asr']){
  const token=$(service+'Token').value.trim();
  if(token)form[service+'Headers']=JSON.stringify({Authorization:'Bearer '+token});
 }
 return form;
}
let savedFilter=null, savingFilter=false;
function syncFilter(){
 const field=$('filterSeconds'),value=field.valueAsNumber;
 const valid=field.validity.valid && Number.isSafeInteger(value) && value>=0;
 field.setCustomValidity(''); // A new edit may correct a previous out-of-range value.
 if(Number.isFinite(value) && !Number.isSafeInteger(value))field.setCustomValidity(tx('请输入整数秒数。'));
 $('saveFilter').disabled=savingFilter || savedFilter===null || !valid || value===savedFilter;
}
function showFilter(seconds){
 savedFilter=seconds;$('filterSeconds').disabled=false;$('filterSeconds').value=String(seconds);
 $('filterBadge').textContent=seconds ? tx('不足 ')+seconds+tx(' 秒') : tx('已关闭');syncFilter();
}
$('filterSeconds').oninput=()=>{$('filterSeconds').setCustomValidity('');$('filterStatus').textContent='';syncFilter()};
$('filterForm').onsubmit=guard(async e=>{
 e.preventDefault();if($('saveFilter').disabled)return;
 const field=$('filterSeconds');savingFilter=true;field.disabled=true;syncFilter();
 try {const seconds=await call('saveRecordingFilter',{seconds:field.valueAsNumber});showFilter(seconds);$('filterStatus').textContent=tx('已保存')}
 finally{savingFilter=false;field.disabled=false;syncFilter()}
});
function showMinutesNoticeAction(permission){
 const button=$('enableMinutesNotices');
 button.hidden=!$('auto').checked || !['denied','undecided'].includes(permission);
 button.textContent=permission==='denied'?tx('通知设置'):tx('开启通知');
}
window.refreshMinutesNoticeAction=guard(async()=>{
 if(!$('auto').checked || $('auto').disabled || $('enableMinutesNotices').disabled)return;
 const permission=await call('minutesNoticePermission');
 if(!$('auto').disabled && !$('enableMinutesNotices').disabled)showMinutesNoticeAction(permission);
});
$('enableMinutesNotices').onclick=guard(async()=>{
 const button=$('enableMinutesNotices');button.disabled=true;
 try{showMinutesNoticeAction(await call('enableMinutesNotices'))}
 finally{button.disabled=false}
});
$('auto').onchange=guard(async()=>{
 const field=$('auto'),next=field.checked;field.disabled=true;
 try{showMinutesNoticeAction(await call('setAutoMinutes',{enabled:next}))}
 catch(e){field.checked=!next;throw e}
 finally{field.disabled=false}
});
window.openMinutesNotice=async id=>{
 sections('history');selected=id;tab='minutes';await refresh();
 if(selected!==id){if(!selected)notice(tx('这场会议已不在历史中。'));return}
 document.querySelector('main').scrollTop=0;
};
let modelSetupMode=false;
function sections(active){
 if(modelSetupMode && active!=='config')return;
 $('notice').textContent='';document.querySelector('main').scrollTop=0;feedback('');
 for(const [page,button] of [['history','navH'],['config','navC'],['prompts','navP'],['shortcut','navK']]){
  $(page).hidden=active!==page;$(button).setAttribute('aria-pressed',String(active===page));
 }
}
$('navH').onclick=guard(async()=>{sections('history');await refresh()});
$('navC').onclick=guard(async()=>{sections('config');await loadCLIs(true)});
$('navP').onclick=()=>sections('prompts');
function beginModelSetup(){
 modelSetupMode=true;
 document.documentElement.classList.add('setup-mode');
 $('configTitle').textContent=tx('欢迎使用速纪');
 $('setupIntro').hidden=false;
 $('modelTabs').hidden=true;
 $('save').textContent=tx('保存并开始使用');
 sections('config');
 $('tabL').click();
 $('configTitle').focus();
}
window.finishModelSetup=()=>{
 if(!modelSetupMode)return;
 modelSetupMode=false;
 document.documentElement.classList.remove('setup-mode');
 $('configTitle').textContent=tx('模型配置');
 $('setupIntro').hidden=true;
 $('modelTabs').hidden=false;
 $('save').textContent=tx('保存配置');
 sections('history');
 renderMinutes();void window.refreshMeetings();void window.refreshMinutesNoticeAction();
};
$('tabL').onclick=()=>{switchPair('tabL','tabA',true);$('llm').hidden=false;$('asr').hidden=true;renderMinutes()};$('tabA').onclick=guard(async()=>{if(modelSetupMode)return;switchPair('tabL','tabA',false);$('llm').hidden=true;$('asr').hidden=false;renderMinutes();await localInfo()});
let modelPoll;
async function localInfo(){
  clearTimeout(modelPoll);
  const engine=$('asrEngine').value;
  if(!['local','paraformer'].includes(engine))return;
  const para=engine==='paraformer',name=para?'Paraformer':'Whisper';
  $('getModel').textContent=tx('下载模型 · ')+(para?'243':'60')+' MB';
  const x=await call('asrInfo',{engine});
  if($('asrEngine').value!==engine)return;
  $('localState').textContent=x.bundled
    ? (x.ready?tx('已内置 Paraformer 中文模型，无需下载，可直接离线转写。'):tx('内置转写资源不完整，请重新安装速纪。'))
    : x.active?(x.received?tx('正在下载 ')+Math.min(100,Math.floor(100*x.received/x.total))+'%':tx('正在准备模型…'))
    : x.ready?tx('模型已就绪，可离线使用。'):tx('尚未安装 ')+name+tx(' 模型。');
  if(!x.ready && savedSpeechKey===engine){
   savedSpeechVerified=false;speechFolded=false;renderMinutes();
  }
  $('getModel').hidden=x.bundled||x.ready;
  $('getModel').disabled=x.installing||x.bundled||x.ready;
  $('importModel').hidden=x.bundled;
  $('importModel').disabled=x.installing||x.bundled;
  if(x.installing)modelPoll=setTimeout(guard(localInfo),750);
}
for(const [id,op] of [['getModel','asrInstall'],['importModel','asrImport']])$(id).onclick=guard(async()=>{
  const engine=$('asrEngine').value;
  $('getModel').disabled=true;$('importModel').disabled=true;$('localState').textContent=tx('正在准备模型…');
  modelPoll=setTimeout(guard(localInfo),750);
  try{await call(op,{engine})}finally{await localInfo()}
});
$('asrEngine').onchange=guard(async()=>{
 $('getModel').hidden=$('importModel').hidden=true;
 $('getModel').disabled=$('importModel').disabled=true;
 $('localState').textContent=tx('正在检查模型…');
 modelUI();renderMinutes();await localInfo()
});$('mode').onchange=()=>{modelUI();renderMinutes()};$('asrFormat').onchange=()=>{modelUI();renderMinutes()};
let cliScanVersion=0, cliChoices=[];
let savedSpeechKey='', savedSpeechVerified=false, speechFolded=false, testingSpeech=false;
let savedModelKey='', savedModelVerified=false, minutesFolded=false, testingModelKey='', savingConfig=false;
const verifiedModels=new Set();
function setArguments(json){
 try{
  const args=JSON.parse(json);
  if(!Array.isArray(args) || !args.every(a=>typeof a==='string'))throw Error();
  cliArguments=args;invalidArguments=null;
 }catch{cliArguments=[];invalidArguments=json}
 drawArguments();
}
function drawArguments(){
 const list=$('cliArgList');
 list.replaceChildren();$('argsWarning').hidden=invalidArguments===null;
 for(const [index,arg] of cliArguments.entries()){
  const row=elem('div','','argument-row'), input=elem('textarea'), remove=elem('button',tx('移除'),'quiet');
  input.rows=1;input.wrap='off';input.value=arg;input.spellcheck=false;input.placeholder=tx('参数值');
  input.setAttribute('aria-label',tx('参数 ')+(index+1));
  input.oninput=()=>{cliArguments[index]=input.value};
  remove.type='button';remove.setAttribute('aria-label',tx('移除参数 ')+(index+1));
  remove.onclick=()=>{
   cliArguments.splice(index,1);drawArguments();modelChanged('llm');
   ($('cliArgList').children[index]?.firstChild || $('addArg')).focus();
  };
  row.append(input,remove);list.append(row);
 }
}
$('addArg').onclick=()=>{
 invalidArguments=null;cliArguments.push('');drawArguments();modelChanged('llm');
 $('cliArgList').lastChild.firstChild.focus();
};

function modelKey(c) {
 if(c.mode==='cli'){
  let args;
  try{args=JSON.parse(c.cliArgs)}catch{args=c.cliArgs}
  return JSON.stringify(['cli',c.cliPath.trim(),args]);
 }
 return JSON.stringify(['api',c.llmURL.trim(),c.llmModel,c.llmBody,c.llmPath,c.llmHeaders,c.llmClear]);
}
function speechKey(c){
 if(c.asrEngine!=='api')return c.asrEngine;
 const formatFields=c.asrFormat==='json'?[c.asrBody]:[c.fileField,c.modelField];
 return JSON.stringify(['api',c.asrURL.trim(),c.asrModel,c.asrPath,c.asrFormat,...formatFields,c.asrHeaders,c.asrClear]);
}
function renderSpeech(form){
 const key=speechKey(form), saved=key===savedSpeechKey && savedSpeechVerified;
 $('speechTick').hidden=!saved;
 $('tabA').setAttribute('aria-label',saved?tx('录音转写，已保存并通过验证'):tx('录音转写'));
 $('speechEditor').hidden=speechFolded;
 $('speechSummary').hidden=!speechFolded;
 $('testA').disabled=testingSpeech || savingConfig || (form.asrEngine==='api' && !form.asrURL.trim());
 if(speechFolded){
  let name=form.asrEngine==='paraformer'?'Paraformer':'Whisper';
  if(form.asrEngine==='api'){
   try{name=form.asrModel.trim() || new URL(form.asrURL).hostname}catch{name=tx('自定义 API')}
  }
  $('speechName').textContent=name;
  $('speechState').textContent=(form.asrEngine==='api'?tx('语音 API'):tx('本机离线'))+tx(' · 已保存')+(saved?'':tx(' · 转写未验证'));
 }
}
function matchesTool(tool,path){return path.trim()===tool.path || path.trim()===tool.command}
function chooseCLI(tool){
 if(matchesTool(tool,$('cliPath').value))return;
 $('cliPath').value=tool.path;setArguments(JSON.stringify(tool.args));
 $('cliPath').dispatchEvent(new Event('input',{bubbles:true}));
}
function renderMinutes(){
 const form=cfg(), key=modelKey(form), saved=key===savedModelKey;
 const needsCLI=form.mode==='cli' && ((!$('minutesCLI').value && !form.cliPath.trim()) || cliNeedsInstallation());
 const noPreset=form.mode==='api' && !$('llmPreset').value;
 const verified=!needsCLI && !noPreset && verifiedModels.has(key);
 const showSavedTick=saved && savedModelVerified && verified;
 $('minutesTick').hidden=!showSavedTick;
 $('tabL').setAttribute('aria-label',showSavedTick?tx('纪要模型，已保存并通过连接测试'):tx('纪要模型'));
 $('minutesEditor').hidden=minutesFolded;
 $('minutesSummary').hidden=!minutesFolded;
 renderSpeech(form);
 $('configFooter').hidden=$('llm').hidden?speechFolded:minutesFolded;
 const speechTab=$('llm').hidden;
 for(const id of ['testL','testLResult'])$(id).hidden=speechTab;
 for(const id of ['testA','testAResult'])$(id).hidden=!speechTab;
 const missingModel=form.mode==='api' && !!minutesAPIPresets[$('llmPreset').value] && !form.llmModel.trim();
 $('testL').disabled=!!testingModelKey || savingConfig || needsCLI || noPreset || missingModel || !(form.mode==='cli'?form.cliPath:form.llmURL).trim();
 $('save').disabled=!savedForm || !!testingModelKey || testingSpeech || savingConfig || (modelSetupMode && !verified) || (!speechTab && (needsCLI || noPreset || missingModel));
 if(minutesFolded){
  const tool=cliChoices.find(t=>matchesTool(t,form.cliPath));
  let name;
  if(form.mode==='cli')name=tool?.name || form.cliPath.split('/').pop();
  else{try{name=form.llmModel.trim() || new URL(form.llmURL).hostname}catch{name=form.llmURL}}
  $('minutesName').textContent=name;
  $('summaryIcon').textContent=form.mode==='cli'?'›_':'↗';
  $('minutesState').textContent=(form.mode==='cli'?tx('命令行工具'):tx('API 密钥'))+tx(' · 已保存')+(verified?'':tx(' · 连接未验证'));
 }
 $('cliVerified').hidden=form.mode!=='cli' || !verified;
}
let cliSetupOptions=[], pendingCLISetup=null, launchingCLISetup=false;
function selectedCLIDefinition(){
 return cliSetupOptions.find(option=>option.command===$('minutesCLI').value);
}
function cliNeedsInstallation(){
 const option=selectedCLIDefinition();
 return !!option && !cliChoices.some(tool=>tool.command===option.command);
}
function updateCLISetupButton(){
 const option=selectedCLIDefinition(),button=$('startCLISetupButton');
 button.hidden=!option;
 button.disabled=launchingCLISetup;
 button.textContent=cliNeedsInstallation()?tx('安装并登录'):tx('在终端登录');
}
$('minutesCLI').onchange=()=>{
 const command=$('minutesCLI').value;
 if(pendingCLISetup?.command!==command)pendingCLISetup=null;
 $('cliSetupStatus').textContent='';
 $('refreshCLISetup').hidden=!pendingCLISetup;
 const tool=cliChoices.find(item=>item.command===command);
 if(tool)chooseCLI(tool);
 $('cliAdvanced').open=command==='custom';
 updateCLISetupButton();
 renderMinutes();
};

async function startCLISetup(option){
 if(launchingCLISetup || !option)return;
 const intent={...option,pathBefore:$('cliPath').value};
 launchingCLISetup=true;
 pendingCLISetup=intent;
 updateCLISetupButton();
 $('cliSetupStatus').textContent=tx('正在打开终端…');
 $('refreshCLISetup').hidden=false;
 try{
  await call('startCLISetup',{command:option.command});
  if(pendingCLISetup===intent)$('cliSetupStatus').textContent=tx('登录 ')+option.name+tx(' 后，点「测试连接」。');
 }catch(err){
  if(pendingCLISetup===intent)pendingCLISetup=null;
  $('cliSetupStatus').textContent='';
  $('refreshCLISetup').hidden=true;
  throw err;
 }finally{
  launchingCLISetup=false;
  updateCLISetupButton();
 }
}

$('startCLISetupButton').onclick=guard(()=>startCLISetup(selectedCLIDefinition()));
window.refreshCLISetup=()=>{
 if(pendingCLISetup && !$('config').hidden && !$('cli').hidden && !$('llm').hidden){
  void loadCLIs(true);
 }
};
$('refreshCLISetup').onclick=guard(()=>loadCLIs(true));

function drawCLIs(tools){
 cliChoices=tools;
 const select=$('minutesCLI'),prior=select.value;
 const available=new Map([...cliSetupOptions,...tools].map(option=>[option.command,option]));
 const options=[new Option(tx('请选择'),'')];
 for(const option of available.values()){
  const item=new Option(option.name,option.command);
  item.dataset.detail=option.path?tx('已安装'):tx('可安装');
  if(!option.path)item.dataset.tone='muted';
  options.push(item);
 }
 options.push(new Option(tx('手动配置'),'custom'));
 select.replaceChildren(...options);
 const current=tools.find(tool=>matchesTool(tool,$('cliPath').value));
 select.value=available.has(prior)||prior==='custom'?prior:current?.command || ($('cliPath').value?'custom':'');
 const pending=pendingCLISetup;
 const found=pending && select.value===pending.command && tools.find(tool=>tool.command===pending.command);
 if(found && !launchingCLISetup){
  if($('mode').value==='cli' && $('cliPath').value===pending.pathBefore)chooseCLI(found);
  pendingCLISetup=null;
  $('refreshCLISetup').hidden=true;
  $('cliSetupStatus').textContent=tx('完成登录后，点「测试连接」再保存。');
 }
 select.setAttribute('aria-busy','false');
 settingsChoices.optionsChanged(select.id);
 updateCLISetupButton();
 renderMinutes();
}
async function loadCLIs(refresh=false){
 const version=++cliScanVersion;
 $('minutesCLI').setAttribute('aria-busy','true');
 try{
  const [tools, options]=await Promise.all([
   call('detectedCLIs',{refresh}),
   cliSetupOptions.length ? cliSetupOptions : call('cliSetupOptions')
  ]);
  if(version!==cliScanVersion)return;
  cliSetupOptions=options;
  drawCLIs(tools);
 }catch{
  if(version===cliScanVersion){
   drawCLIs([]);
   $('cliSetupStatus').textContent=tx('暂时无法读取已安装的工具，可以手动配置。');
  }
 }
}

const minutesAPIPresets={
 deepseek:{url:'https://api.deepseek.com/chat/completions',model:'deepseek-v4-flash',extra:{reasoning_effort:'none'}},
 qwen:{url:'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',model:'qwen-plus',extra:{enable_thinking:false}},
 kimi:{url:'https://api.moonshot.cn/v1/chat/completions',model:'kimi-k3.1-pro',extra:{reasoning_effort:'low'}},
 glm:{url:'https://open.bigmodel.cn/api/paas/v4/chat/completions',model:'glm-4.7-flash',extra:{thinking:{type:'disabled'}}},
 doubao:{url:'https://ark.cn-beijing.volces.com/api/v3/chat/completions',model:'doubao-seed-2-0-lite-260428',extra:{thinking:{type:'disabled'}}},
 minimax:{url:'https://api.minimax.cn/v1/chat/completions',model:'MiniMax-M3.1-Flash'},
 hunyuan:{url:'https://api.hunyuan.cloud.tencent.com/v1/chat/completions',model:'hunyuan-turbos-latest'},
 ernie:{url:'https://qianfan.baidubce.com/v2/chat/completions',model:'ernie-4.5-turbo-128k'}
};
let llmCredentialEndpoint='';
function scopeMinutesCredential(){
 const endpoint=$('llmURL').value.trim();
 if(endpoint!==llmCredentialEndpoint){
  $('llmToken').value=$('llmHeaders').value='';
  $('llmClear').checked=false;
 }
 llmCredentialEndpoint=endpoint;
}
function restoreMinutesPreset(){
 const endpoint=$('llmURL').value.trim();
 llmCredentialEndpoint=endpoint;
 $('llmPreset').value=Object.keys(minutesAPIPresets).find(id=>minutesAPIPresets[id].url===endpoint) || (endpoint?'custom':'');
 $('llmKeyField').hidden=!$('llmPreset').value;
}
$('llmPreset').onchange=()=>{
 const id=$('llmPreset').value,preset=minutesAPIPresets[id];
 $('llmApiAdvanced').open=id==='custom';
 $('llmKeyField').hidden=!id;
 if(preset){
  $('llmURL').value=preset.url;
  $('llmModel').value=preset.model;
  $('llmBody').value=JSON.stringify({model:'{model}',messages:[{role:'user',content:'{prompt}'}],stream:false,...preset.extra});
  $('llmPath').value='choices.0.message.content';
  scopeMinutesCredential();
 }
 modelChanged('llm');
};
$('openModelGuide').onclick=guard(()=>call('openModelGuide'));
async function testMinutes(){
 if(testingModelKey || savingConfig)return;
 const form=cfg(), key=modelKey(form);
 if($('testL').disabled)return;
 testingModelKey=key;verifiedModels.delete(key);renderMinutes();
 $('testLResult').textContent=tx('正在测试…');
 try{
  await call('test',{target:'llm',config:form});
  verifiedModels.add(key);
  if(modelKey(cfg())===key){
   $('testLResult').textContent=key===savedModelKey && savedModelVerified?tx('连接测试通过'):tx('测试通过，待保存');
  }
 }catch(error){
  if(key===savedModelKey)savedModelVerified=false;
  if(modelKey(cfg())===key){
   const reason=error.message || String(error);
   $('testLResult').textContent=reason;
  }
 }finally{testingModelKey='';renderMinutes()}
}
$('testL').onclick=guard(testMinutes);
$('editMinutes').onclick=()=>{
 minutesFolded=false;renderMinutes();$('testLResult').textContent='';$('mode-picker').focus();
};
$('editSpeech').onclick=()=>{
 speechFolded=false;renderMinutes();$('testAResult').textContent='';$('asrEngine-picker').focus();
};
$('choose').onclick=guard(async()=>{const p=await call('choose');if(p){$('cliPath').value=p;$('cliPath').dispatchEvent(new Event('input',{bubbles:true}))}});
function modelChanged(service){
 $(service==='llm'?'testLResult':'testAResult').textContent=tx('有未保存的修改');
 for(const field of ['llm','asr']){
  const raw=$(field+'Headers'), token=$(field+'Token'), clear=$(field+'Clear');
  token.disabled=!!raw.value || clear.checked;raw.disabled=!!token.value || clear.checked;
  clear.disabled=!!token.value || !!raw.value;
 }
 renderMinutes();
}
$('config').oninput=e=>{
 if(e.target.id==='cliPath'){
  const select=$('minutesCLI');
  const tool=cliChoices.find(item=>item.command===select.value);
  if(tool && !matchesTool(tool,$('cliPath').value)){
   select.value='custom';
   select.dispatchEvent(new Event('change',{bubbles:true}));
  }
 }
 if(e.target.id==='llmURL'){
  scopeMinutesCredential();
  const preset=minutesAPIPresets[$('llmPreset').value];
  if(preset && preset.url!==$('llmURL').value.trim()){
   $('llmPreset').value='custom';
   settingsChoices.sync();
  }
 }
 if(e.target.matches('input,textarea,select'))modelChanged(e.target.closest('#llm')?'llm':'asr');
};
$('save').onclick=guard(async()=>{
 if($('save').disabled || !savedForm || savingConfig || testingModelKey || testingSpeech)return;
 const draft=cfg(), fromMinutes=!$('llm').hidden, service=fromMinutes?'llm':'asr';
 const form={...savedForm};
 for(const k of Object.keys(draft)){
  const minutesField=k.startsWith('llm') || ['mode','cliPath','cliArgs'].includes(k);
  if(minutesField===fromMinutes)form[k]=draft[k];
 }
 let finishedSetup=false;
 savingConfig=true;renderMinutes();
 try{
  const result=await call('save',{config:form,fromMinutes,fromSpeech:!fromMinutes});
  finishedSetup=!!result.finishedModelSetup;
  const unchanged=cfg()[service+'Headers']===form[service+'Headers'] && cfg()[service+'Clear']===form[service+'Clear'];
  if(unchanged){
   for(const suffix of ['Token','Headers'])$(service+suffix).value='';
   $(service+'Clear').checked=false;
   for(const suffix of ['Token','Headers','Clear'])$(service+suffix).disabled=false;
  }
  savedForm={...form,llmHeaders:'',llmClear:false,asrHeaders:'',asrClear:false};
  if(fromMinutes){
   savedModelKey=result.configured?modelKey(savedForm):'';
   savedModelVerified=!!result.verified;
   if(form.mode==='api')for(const k of verifiedModels)if(JSON.parse(k)[0]==='api')verifiedModels.delete(k);
   if(result.verified)verifiedModels.add(modelKey(savedForm));else verifiedModels.delete(modelKey(savedForm));
   minutesFolded=!!savedModelKey && modelKey(cfg())===savedModelKey;
   $('testLResult').textContent=modelKey(cfg())===modelKey(savedForm)?tx('已保存到本机'):tx('有未保存的修改');
   if(!finishedSetup && minutesFolded && !$('llm').hidden){renderMinutes();$('editMinutes').focus()}
  }else{
   savedSpeechKey=result.speechSaved?speechKey(savedForm):'';
   savedSpeechVerified=!!result.speechVerified;
   speechFolded=!!savedSpeechKey && speechKey(cfg())===savedSpeechKey;
   $('testAResult').textContent=speechKey(cfg())===speechKey(savedForm)?tx('已保存到本机'):tx('有未保存的修改');
   if(speechFolded && !$('asr').hidden){renderMinutes();$('editSpeech').focus()}
  }
 }finally{savingConfig=false;if(!finishedSetup)renderMinutes()}
});
$('testA').onclick=guard(async()=>{
 if(testingSpeech || savingConfig)return;
 const form=cfg(), key=speechKey(form);
 testingSpeech=true;renderMinutes();
 $('testAResult').textContent=tx('正在识别样音…');
 try{
  const text=await call('test',{target:'asr',config:form});
  if(speechKey(cfg())===key){
   $('testAResult').textContent=text+(key===savedSpeechKey && savedSpeechVerified?'':tx(' · 待保存'));
  }
 }catch(error){
  if(savedSpeechKey===key)savedSpeechVerified=false;
  if(speechKey(cfg())===key)$('testAResult').textContent=error.message||String(error);
 }finally{testingSpeech=false;renderMinutes()}
});
let builtInPrompt='', savedPrompt='', savingPrompt=false, promptMeeting='';
const meetingDrafts=new Map(), savingMeetingPrompts=new Set();
function initPrompts(config){
 builtInPrompt=config.defaultMinutesPrompt;
 savedPrompt=config.minutesPrompt || builtInPrompt;
 $('globalPrompt').value=savedPrompt;renderPrompt();
}
function renderPrompt(){
 const value=$('globalPrompt').value.trim();
 $('savePrompt').disabled=savingPrompt || !builtInPrompt || !value || value===savedPrompt;
 $('resetPrompt').disabled=savingPrompt || !builtInPrompt || value===builtInPrompt;
}
$('globalPrompt').oninput=()=>{
 $('promptStatus').textContent=$('globalPrompt').value.trim()===savedPrompt?'':tx('有未保存的修改');
 renderPrompt();
};
$('resetPrompt').onclick=()=>{$('globalPrompt').value=builtInPrompt;$('globalPrompt').oninput();$('globalPrompt').focus()};
$('savePrompt').onclick=guard(async()=>{
 const prompt=$('globalPrompt').value.trim();if(!prompt || savingPrompt)return;
 savingPrompt=true;renderPrompt();
 try{
  await call('savePrompt',{prompt});savedPrompt=prompt;
  $('promptStatus').textContent=$('globalPrompt').value.trim()===prompt?tx('提示词已保存'):tx('有未保存的修改');
 }finally{savingPrompt=false;renderPrompt()}
});
function meetingPromptDirty(){
 return selected && meetingDrafts.has(selected);
}
function showMeetingPrompt(){
 const panel=$('meetingPromptPanel');panel.hidden=!doc || tab!=='minutes';
 if(!doc)return;
 if(promptMeeting!==selected){
  promptMeeting=selected;panel.open=false;$('meetingPromptStatus').textContent='';
 }
 const stored=doc.minutesPrompt || '', draft=meetingDrafts.get(selected);
 const custom=draft?draft.custom:!!stored, text=draft?draft.text:(stored || savedPrompt);
 const input=$('meetingPromptText'),saving=savingMeetingPrompts.has(selected);
 if(input.value!==text)input.value=text;
 $('useMeetingPrompt').checked=custom;$('meetingPromptField').hidden=!custom;
 $('useMeetingPrompt').disabled=input.disabled=saving || busy.includes(selected);
 $('saveMeetingPrompt').disabled=!draft || saving || busy.includes(selected) || (custom && !text.trim());
 if(draft)$('meetingPromptStatus').textContent=tx('保存后可生成纪要');
 $('process').disabled=busy.includes(selected) || meetingPromptDirty() || minutesEdits.has(selected) || saving || ['记录中','未录制'].includes(doc.status);
}
function editMeetingPrompt(){
 const custom=$('useMeetingPrompt').checked, text=$('meetingPromptText').value;
 if(custom===!!doc.minutesPrompt && (!custom || text.trim()===doc.minutesPrompt))meetingDrafts.delete(selected);
 else meetingDrafts.set(selected,{custom,text});
 $('meetingPromptStatus').textContent='';showMeetingPrompt();
}
$('useMeetingPrompt').onchange=editMeetingPrompt;$('meetingPromptText').oninput=editMeetingPrompt;
$('saveMeetingPrompt').onclick=guard(async()=>{
 const id=selected, draft=meetingDrafts.get(id);if(!draft || savingMeetingPrompts.has(id))return;
 savingMeetingPrompts.add(id);showMeetingPrompt();
 try{
  await call('savePrompt',{id,inherit:!draft.custom,prompt:draft.text});
  meetingDrafts.delete(id);
  if(selected===id){
   doc.minutesPrompt=draft.custom?draft.text.trim():'';
   $('meetingPromptStatus').textContent=tx('已保存，下次生成纪要时生效');
   await refresh();
  }
 }finally{savingMeetingPrompts.delete(id);if(selected===id)showMeetingPrompt()}
});
function meetingTitle(item){
 if(english && /^会议 · \d{2}月\d{2}日 \d{2}:\d{2}$/.test(item.title))return 'Meeting · '+stamp(item.time);
 return item.title;
}
function stamp(t){return new Date(t*1000).toLocaleString(uiLocale,{year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit'})}
function duration(s=0){s=Math.floor(s);return Math.floor(s/60)+tx('分')+String(s%60).padStart(2,'0')+tx('秒')}
function elem(t,txt,cls){const e=document.createElement(t);if(txt)e.textContent=txt;if(cls)e.className=cls;return e}
const minutesEdits=new Map();
let displayedReport='';
function showMinutesEditor(edit){
 const form=$('minutesEditorForm'), field=$('minutesEditorBody');
 form.hidden=!edit;
 if(!edit)return;
 if(field.value!==edit.text)field.value=edit.text;
 const saving=edit.saving===true;
 field.disabled=$('cancelMinutesBody').disabled=saving;
 $('syncMinutesBody').disabled=$('saveMinutesBody').disabled=saving || busy.includes(selected) || !edit.text.trim() || edit.text===edit.original;
}
function showReport(){
 const markup=tab==='minutes' ? doc?.reportBody || '' : '';
 const edit=markup ? minutesEdits.get(selected) : undefined;
 const container=$('minutesReport');
 $('editMinutesBody').disabled=busy.includes(selected);
 container.hidden=$('reportActions').hidden=!markup || !!edit;
 const pending=doc?.syncPending, count=doc?.syncedCount;
 const status=pending?(busy.includes(selected)?tx('正在核对本场纪要…'):tx('修改已保存。点「重新生成纪要」同步更新相关内容。')):
  count===0?tx('没有其他需要同步的内容'):count>0?tx('已同步更新 ')+count+tx(' 处'):doc?.canUndo?tx('已重新生成纪要'):'';
 $('revisionBar').hidden=!markup || !!edit || !status;
 $('revisionStatus').textContent=status;
 $('undoRegeneration').hidden=!doc?.canUndo;
 $('undoRegeneration').disabled=busy.includes(selected);
 $('document').hidden=!!markup;
 showMinutesEditor(edit);
 if(markup!==displayedReport){
  // The native formatter escapes model and meeting text before emitting any markup.
  container.innerHTML=markup;displayedReport=markup;
 }
}
$('editMinutesBody').onclick=()=>{
 if(!doc?.minutes || busy.includes(selected))return;
 minutesEdits.set(selected,{original:doc.minutes,text:doc.minutes});
 showDoc();
 $('minutesEditorBody').focus();
};
$('minutesEditorBody').oninput=()=>{
 const edit=minutesEdits.get(selected);
 if(!edit)return;
 edit.text=$('minutesEditorBody').value;
 showMinutesEditor(edit);
};
$('cancelMinutesBody').onclick=()=>{
 minutesEdits.delete(selected);
 showDoc();
 $('editMinutesBody').focus();
};
$('undoRegeneration').onclick=guard(async()=>{
 const id=selected;
 if(!doc?.canUndo || busy.includes(id))return;
 $('undoRegeneration').disabled=true;
 try{
  await call('undoRegeneration',{id,original:doc.minutes});
  if(id===selected)notice(tx('已恢复到手动修改后的版本。'));
 }finally{await refresh()}
});
$('minutesEditorForm').onsubmit=guard(async event=>{
 event.preventDefault();
 const id=selected, edit=minutesEdits.get(id);
 if(!edit || $('saveMinutesBody').disabled)return;
 const sync=event.submitter===$('syncMinutesBody');
 edit.saving=true;
 showMinutesEditor(edit);
 try {
  const updated=await call('saveMinutes',{id,text:edit.text,original:edit.original});
  minutesEdits.delete(id);
  if(selected===id){
   doc=updated;
   draw();
   if(tab==='minutes')$('editMinutesBody').focus();
   notice(sync && updated.syncPending?tx('修改已保存，正在同步相关内容…'):tx('纪要已保存。'));
  }
  if(sync && updated.syncPending){
   try{await call('process',{id})}finally{await refresh();if(selected===id)notice('')}
  }else await refresh();
 } finally {
  edit.saving=false;
  if(selected===id)showReport();
 }
});
$('minutesReport').onclick=e=>{
 const link=e.target.closest('.mr-outline a');
 if(link){e.preventDefault();document.getElementById(link.hash.slice(1))?.scrollIntoView({block:'start'})}
};
$('reportActions').onclick=guard(async e=>{
 const button=e.target.closest('button[data-format]');if(!button)return;
 const buttons=Array.from($('reportActions').querySelectorAll('button[data-format]'));
 buttons.forEach(b=>b.disabled=true);
 try{if(await call('exportMinutes',{id:selected,format:button.dataset.format}))notice(tx('会议纪要已导出。'))}
 finally{buttons.forEach(b=>b.disabled=false)}
});
function showDoc(){showMeetingPrompt();showReport();for(const [key,v] of [['tabM','minutes'],['tabT','text'],['tabD','doubao']])$(key).setAttribute('aria-pressed',String(tab===v));$('tabD').hidden=!doc?.doubao;const text=doc?.[tab];$('document').textContent=(tab==='doubao'&&doc?.doubao&&!doc.doubaoComplete?tx('已保存部分听写 · 尚未完成整场会议\n\n'):'')+(text || (tab==='minutes'?tx('纪要将在转写和整理完成后显示。'):tx('完成转写后，这里会显示带分段时间的逐字稿。')))}
function glyph(name){const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg'),use=document.createElementNS(ns,'use');svg.setAttribute('class','icon');svg.setAttribute('aria-hidden','true');use.setAttribute('href','#i-'+name);svg.append(use);return svg}
let importToken='', choosingMedia=false, cancellingImport=false;
window.showMediaImport=state=>{
 const current=state?.token||'';
 if(importToken!==current)cancellingImport=false;
 importToken=current;
 $('importMedia').disabled=choosingMedia||!!current;
 $('importCard').hidden=!current;
 if(!current)return;
 $('importName').textContent=state.name;
 $('cancelImport').disabled=cancellingImport;
 const percent=Math.max(0,Math.min(99,Number(state.percent)||0));
 $('importStatus').textContent=cancellingImport?tx('正在取消…'):tx('正在提取音频')+(percent?' · '+percent+'%':'…');
 if(percent)$('importProgress').value=percent;else $('importProgress').removeAttribute('value');
};
$('cancelImport').onclick=guard(async()=>{
 if(!importToken||cancellingImport)return;
 cancellingImport=true;$('cancelImport').disabled=true;$('importStatus').textContent=tx('正在取消…');
 await call('cancelMediaImport',{token:importToken});
});
$('importMedia').onclick=guard(async()=>{
 if(choosingMedia||importToken)return;
 choosingMedia=true;$('importMedia').disabled=true;
 try{
  const id=await call('importMedia');
  if(!id)return;
  if(!selected&&!$('history').hidden){selected=id;tab='minutes';document.querySelector('main').scrollTop=0}
  await refresh();
 }finally{choosingMedia=false;$('importMedia').disabled=!!importToken}
});
const mediaLabel=item=>item.mediaKind==='video'?tx('视频导入'):item.mediaKind==='audio'?tx('音频导入'):'';
let deleting='',noticeTimer;
function notice(text){clearTimeout(noticeTimer);$('notice').textContent=text;noticeTimer=setTimeout(()=>{$('notice').textContent=''},4500)}
const locked=item=>busy.includes(item.id)||item.status==='记录中';
function deleteUI(b,item){b.disabled=!!deleting||locked(item);b.title=locked(item)?tx('录音或处理完成后可删除'):tx('删除这场会议');b.setAttribute('aria-label',tx('删除「')+meetingTitle(item)+(english?'”':'」'))}
async function removeMeeting(id){if(!id||deleting)return;deleting=id;draw();try{
 if(await call('trashMeeting',{id})){minutesEdits.delete(id);if(selected===id){selected='';doc=null}await refresh();notice(tx('已将会议移到废纸篓。'))}
 }finally{deleting='';draw()}}
function dayLabel(t){const d=new Date(t*1000),now=new Date(),y=new Date(now);y.setDate(y.getDate()-1);const day=d.toDateString();return day===now.toDateString()?tx('今天'):day===y.toDateString()?tx('昨天'):d.toLocaleDateString(uiLocale,{year:'numeric',month:'long',day:'numeric'})}
function draw(){const active=!!selected;$('importMedia').hidden=active;$('list').hidden=active;$('historySummary').hidden=active;$('recordingOptions').hidden=active;$('detail').hidden=!active;$('total').textContent=list.length;
 if(!active){const row=$('list');row.replaceChildren();if(!list.length){const box=elem('div','','empty'),mark=elem('span','','empty-icon');mark.append(glyph('wave'));box.append(mark,elem('strong',tx('还没有会议记录')),elem('p',tx('点击麦克风录音，或导入音视频生成纪要。')));row.append(box)}
 let lastDay='';for(const item of list){const day=dayLabel(item.time);if(day!==lastDay){row.append(elem('h3',day,'date-label'));lastDay=day}
 const line=elem('div','','meeting-row'),b=elem('button','','meeting'),wrap=elem('span','','meeting-copy'),mark=elem('span','','audio-icon');mark.append(glyph(item.mediaKind==='video'?'video':'wave'));wrap.append(elem('strong',meetingTitle(item)),elem('small',(mediaLabel(item)?mediaLabel(item)+' · ':String(item.title).startsWith('会议 · ')?tx('录音时长 '):new Date(item.time*1000).toLocaleTimeString(uiLocale,{hour:'2-digit',minute:'2-digit'})+' · ')+duration(item.duration)));const state=elem('span',tx(item.status),'pill'+(item.status==='纪要已生成'?' ready':busy.includes(item.id)?' working':''));b.append(mark,wrap,state);
 b.onclick=guard(async()=>{selected=item.id;tab='minutes';await refresh();if(doc?.text&&(!doc.minutes||doc.status==='已转写')){tab='text';showDoc()}document.querySelector('main').scrollTop=0});const del=elem('button','','danger remove-row');del.append(glyph('trash'),elem('span',tx('删除')));deleteUI(del,item);del.onclick=guard(()=>removeMeeting(item.id));line.append(b,del);row.append(line)}return}
 if(!doc)return;deleteUI($('deleteDetail'),doc);$('title').textContent=meetingTitle(doc);$('reveal').textContent=doc.importedName?tx('显示音频文件'):tx('显示原录音');$('meta').textContent=[mediaLabel(doc),stamp(doc.time),duration(doc.duration),tx(doc.status),doc.transcriptionSource?.engine==='paraformer'?'Paraformer':null,doc.progress].filter(Boolean).join(' · ');$('reason').textContent=doc.error||'';
 $('play').textContent=playing===selected?tx('停止播放'):doc.importedName?tx('播放音频'):tx('播放录音');const invalid=['记录中','未录制'].includes(doc.status);
 $('redoTranscription').hidden=!doc.hasRecording||!doc.text;$('redoTranscription').disabled=invalid||busy.includes(selected);
 $('process').disabled=busy.includes(selected)||invalid;$('play').disabled=invalid;$('reveal').disabled=invalid;$('process').textContent=busy.includes(selected)?tx('处理中…'):doc.minutes?tx('重新生成纪要'):doc.text?tx('生成纪要'):tx('转写并整理');fitMeetingActions();showDoc()}
async function refresh(){const tick=++refreshEpoch,id=selected;const x=await call('list');const exists=id&&x.list.some(item=>item.id===id);const d=exists?await call('detail',{id}):null;if(tick!==refreshEpoch||id!==selected)return;if(id&&!exists)selected='';list=x.list;busy=x.busy;playing=x.playing;doc=d;window.showMediaImport(x.mediaImport);draw()}
// Move the actual controls so actions, focus order and disabled state stay in sync.
const meetingBar=$('meetingActions'), more=$('meetingMore'), extra=$('meetingExtra');
function fitMeetingActions(){
 const width=meetingBar.clientWidth;
 if(!width)return;
 const compact=width<($('redoTranscription').hidden?(english?535:420):(english?700:600));
 if(compact===!more.hidden)return;
 more.open=false;
 if(compact){extra.append($('reveal'),$('redoTranscription'),$('deleteDetail'));more.hidden=false}
 else{$('process').before($('reveal'));more.before($('redoTranscription'),$('deleteDetail'));more.hidden=true}
}
new ResizeObserver(fitMeetingActions).observe(meetingBar);
document.addEventListener('click',e=>{if(more.open&&(!more.contains(e.target)||extra.contains(e.target)))more.open=false});
more.addEventListener('keydown',e=>{if(more.open&&e.key==='Escape'){e.preventDefault();more.open=false;more.querySelector('summary').focus()}});
more.addEventListener('focusout',e=>{if(e.relatedTarget&&!more.contains(e.relatedTarget))more.open=false});
$('deleteDetail').onclick=guard(()=>removeMeeting(selected));
window.refreshMeetings=guard(async()=>{if(!modelSetupMode)await refresh()});$('back').onclick=guard(async()=>{selected='';await refresh()});
$('tabD').onclick=()=>{tab='doubao';showDoc()};$('tabM').onclick=()=>{tab='minutes';showDoc()};$('tabT').onclick=()=>{tab='text';showDoc()};
$('redoTranscription').onclick=guard(async()=>{
 const id=selected;$('redoTranscription').disabled=true;
 try{await call('process',{id,transcriptionOnly:true});if(selected===id)tab='text'}finally{await refresh()}
});
$('play').onclick=guard(()=>call('play',{id:selected}));$('reveal').onclick=guard(()=>call('reveal',{id:selected}));$('process').onclick=guard(async()=>{$('process').disabled=true;try{await call('process',{id:selected})}finally{await refresh()}});
guard(async()=>{const c=await call('config');showFilter(c.shortRecordingSeconds);$('auto').checked=!!c.auto;$('auto').disabled=false;for(const k of keys)if(typeof c[k]==='string')$(k).value=c[k];setArguments(c.cliArgs ?? '[]');restoreMinutesPreset();savedForm=cfg();initPrompts(c);modelUI();
 if(c.speechSetupSaved){
  savedSpeechKey=speechKey(cfg());savedSpeechVerified=!!c.speechVerification;speechFolded=true;
 }
 if(c.minutesModelSaved){
  savedModelKey=modelKey(cfg());savedModelVerified=!!c.minutesVerification;minutesFolded=true;
 }
 if(c.minutesVerification)verifiedModels.add(modelKey(cfg()));
 if(c.requiresModelSetup)beginModelSetup();
 else void window.refreshMinutesNoticeAction();
 renderMinutes();await Promise.all([window.refreshMeetings(),loadCLIs()])})();

let suggested={code:15,mods:2048,label:'⌥R'},combination={...suggested},readingKey=false,keyLoad=0;
function renderKey(){$('combination').textContent=combination.label}
function chooseKey(c){combination={code:c.code,mods:c.mods,label:c.label};$('keyEnabled').checked=true;renderKey();$('keyResult').textContent=tx('尚未保存')}
function lockKeys(b){for(const k of ['saveKey','capture','useDefault','keyEnabled','keyLogin'])$(k).disabled=b}
$('navK').onclick=guard(async()=>{sections('shortcut');
 const token=++keyLoad;lockKeys(true);try{const s=await call('shortcutGet');if(token!==keyLoad)return;suggested=s.recommended;combination={code:s.code,mods:s.mods,label:s.label};renderKey();
 $('keyEnabled').checked=s.hasBinding?!!s.enabled:true;$('keyLogin').checked=!!s.login;$('openLogin').hidden=!s.approval;
 $('keyResult').textContent=s.activationError || (s.registered?tx('已启用 ')+combination.label+(english?'. ':'。')+(s.approval?tx('登录启动还需在系统设置中允许。'):s.login?tx('登录 Mac 后可直接按键录音。'):tx('按一次开始，再按一次完成。')):s.enabled?tx('快捷键尚未注册，点击保存可重试。'):s.hasBinding?tx('快捷键未启用'):tx('快捷键尚未启用，点击保存可重试。'));
 }finally{if(token===keyLoad)lockKeys(false)}});
function shortcutChanged(){
 $('keyResult').textContent=tx('尚未保存，点「保存快捷键」后生效。');
}
$('keyLogin').onchange=()=>{if($('keyLogin').checked)$('keyEnabled').checked=true;shortcutChanged()};
$('keyEnabled').onchange=()=>{if(!$('keyEnabled').checked)$('keyLogin').checked=false;shortcutChanged()};
$('useDefault').onclick=()=>chooseKey(suggested);
$('capture').onclick=guard(async()=>{if(readingKey)return;readingKey=true;lockKeys(true);try{const c=await call('shortcutRecord');if(Number.isInteger(c.code))chooseKey(c)}finally{readingKey=false;lockKeys(false)}});
$('saveKey').onclick=guard(async()=>{if(readingKey)return;lockKeys(true);$('keyResult').textContent=tx('正在应用…');try{$('keyResult').textContent=await call('shortcutSave',{shortcut:{...combination,enabled:$('keyEnabled').checked,login:$('keyLogin').checked}});const s=await call('shortcutGet');$('openLogin').hidden=!s.approval;$('keyLogin').checked=!!s.login}catch(e){$('keyResult').textContent=e.message||String(e)}finally{lockKeys(false)}});
$('openLogin').onclick=guard(()=>call('loginSettings'));
