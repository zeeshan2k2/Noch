const HOST = 'com.nochy.bridge';
let port = null, retryAfter = 0, selectedTab = null, selectedOrigin = null, selectedSession = null;
let latest = null, lastSource = 0;
const states = new Map();
const knownOrigins = new Set(['https://music.youtube.com','https://www.youtube.com']);
const loaded = chrome.storage.session.get(['selectedTab','selectedOrigin']).then(value => {
  selectedTab = value.selectedTab ?? null; selectedOrigin = value.selectedOrigin ?? null;
});
function validSender(sender) {
  try {
    const origin = new URL(sender.url).origin;
    return sender.id === chrome.runtime.id && sender.frameId === 0 &&
      (knownOrigins.has(origin) || (sender.tab.id === selectedTab && origin === selectedOrigin));
  } catch { return false; }
}
function post(message) { try { port?.postMessage({version:1,...message}); } catch { port = null; } }
function connect() {
  if (port || Date.now() < retryAfter) return;
  try {
    const current = chrome.runtime.connectNative(HOST); port = current;
    current.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      if (port === current) port = null;
      retryAfter = Date.now() + 5000;
      chrome.action.setBadgeText({text:'!'});
      chrome.action.setTitle({title:'Open Noch → Connect Chrome to finish setup.'});
    });
    current.onMessage.addListener(async request => {
      await loaded;
      if (request?.version !== 1 || request.type !== 'command' || typeof request.requestID !== 'string' ||
        request.requestID.length > 128 || request.sessionID !== selectedSession ||
        !['play','pause','previous','next'].includes(request.command)) return;
      let result;
      try { result = await chrome.tabs.sendMessage(selectedTab, request); }
      catch { result = {success:false,error:'The selected browser player is unavailable.'}; }
      post({type:'result',result:{requestID:request.requestID,sessionID:request.sessionID,success:result?.success === true,error:result?.error ?? null}});
    });
    if (latest) post({type:'snapshot',snapshot:latest});
  } catch { retryAfter = Date.now() + 5000; }
}
async function select(tabID, origin) {
  post({type:'disconnected'});
  selectedTab = tabID; selectedOrigin = origin; selectedSession = null; latest = null;
  await chrome.storage.session.set({selectedTab,selectedOrigin});
}
chrome.runtime.onMessage.addListener((message,sender,respond) => {
  if (message?.type !== 'source' || JSON.stringify(message).length > 65536) return;
  (async () => {
    await loaded;
    if (!validSender(sender)) { respond({selected:false}); return; }
    const snapshot = message.snapshot;
    if (snapshot && (snapshot.version !== 1 || snapshot.sessionID !== message.sessionID ||
      typeof snapshot.sessionID !== 'string' || snapshot.sessionID.length > 256 ||
      !Number.isInteger(snapshot.sequence) || snapshot.sequence < 0)) { respond({selected:false}); return; }
    const wasPlaying = states.get(sender.tab.id)?.status === 'playing';
    states.set(sender.tab.id, snapshot);
    // A newly playing tab can replace a paused/missing source; ongoing updates
    // from two simultaneously playing tabs do not alternate selection.
    if (selectedTab === null || (snapshot?.status === 'playing' && !wasPlaying && latest?.status !== 'playing')) {
      await select(sender.tab.id,new URL(sender.url).origin);
    }
    if (sender.tab.id !== selectedTab) { respond({selected:false}); return; }
    if (selectedSession && selectedSession !== message.sessionID) post({type:'disconnected'});
    selectedSession = message.sessionID; latest = snapshot; lastSource = Date.now();
    connect();
    if (snapshot) {
      post({type:'snapshot',snapshot}); chrome.action.setBadgeText({text:''});
      chrome.action.setTitle({title:`Noch connected to ${snapshot.sourceName || 'this player'}`});
    } else post({type:'disconnected'});
    respond({selected:true});
  })();
  return true;
});
chrome.action.onClicked.addListener(async tab => {
  await loaded;
  let origin;
  try { const url = new URL(tab.url); if (url.protocol !== 'https:') return; origin = url.origin; } catch { return; }
  await select(tab.id,origin);
  try {
    await chrome.scripting.executeScript({target:{tabId:tab.id},files:['adapter.js']});
    await chrome.scripting.executeScript({target:{tabId:tab.id},world:'MAIN',files:['page-identity.js']});
    await chrome.tabs.sendMessage(tab.id,{version:1,type:'refresh'});
  } catch { chrome.action.setBadgeText({text:'?'}); }
});
chrome.tabs.onRemoved.addListener(async tabID => {
  await loaded; states.delete(tabID);
  if (selectedTab !== tabID) return;
  selectedTab = null; selectedOrigin = null; selectedSession = null; latest = null;
  await chrome.storage.session.remove(['selectedTab','selectedOrigin']); post({type:'disconnected'});
});
chrome.tabs.onUpdated.addListener(async (tabID,change) => {
  await loaded;
  if (tabID === selectedTab && change.status === 'loading') {
    latest = null; selectedSession = null; post({type:'disconnected'});
  }
});
chrome.alarms.create('nochy-reconnect',{periodInMinutes:0.5});
chrome.alarms.onAlarm.addListener(async () => {
  await loaded; if (selectedTab === null) return;
  connect();
  try { await chrome.tabs.sendMessage(selectedTab,{version:1,type:'refresh'}); }
  catch { latest = null; post({type:'disconnected'}); }
});
setInterval(() => {
  if (latest && Date.now() - lastSource > 8000) { latest = null; selectedSession = null; post({type:'disconnected'}); }
  post({type:'heartbeat'});
},4000);
