const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
function fixture(hostname = 'music.youtube.com', withMedia = true) {
  let listener, pageListener, nextClicks = 0, previousClicks = 0;
  const messages = [];
  const media = {currentSrc:'https://media.example/song',currentTime:12,duration:100,paused:false,ended:false,readyState:4,
    play:async () => {media.paused=false;},pause:() => {media.paused=true;}};
  const previous = {getAttribute:() => null,click:() => previousClicks++};
  const next = {getAttribute:() => null,click:() => nextClicks++};
  const location = {hostname,origin:`https://${hostname}`,href:`https://${hostname}/music`};
  const document = {querySelectorAll:() => withMedia ? [media] : [],addEventListener(){},
    querySelector:selector => selector.includes('previous') || selector.includes('prev-') ? previous : selector.includes('next') ? next : null};
  const window = {addEventListener:(name,handler) => {pageListener=handler;}};
  const context = {document,window,location,crypto:{randomUUID:() => 'session'},URL,Date,console,
    setInterval(){},setTimeout(callback){callback();},clearTimeout(){},
    chrome:{runtime:{id:'extension',sendMessage:async message => messages.push(message),onMessage:{addListener:handler => listener=handler}}}};
  vm.runInNewContext(fs.readFileSync('BrowserExtension/NochBrowserExtension/adapter.js','utf8'),context);
  function identify(changes = {},origin = location.origin) {
    pageListener({source:window,origin,data:{type:'nochy.identity',version:1,trackID:'abcdefghijk',title:'A song',artist:'An artist',
      source:withMedia ? media.currentSrc : '',artworkURL:'https://lh3.googleusercontent.com/art',playbackState:'playing',...changes}});
  }
  async function send(request,sender = {id:'extension'}) {
    return new Promise(resolve => {if (listener(request,sender,resolve) !== true) resolve(undefined);});
  }
  return {identify,send,messages,media,get nextClicks(){return nextClicks;},get previousClicks(){return previousClicks;}};
}
(async () => {
  const f = fixture();
  assert.equal(f.messages[0].snapshot,null,'No fabricated track before metadata');
  f.identify({},'https://untrusted.example'); assert.equal(f.messages.length,1,'Reject wrong page origin');
  f.identify({trackID:''}); assert.equal(f.messages.length,1,'Reject missing identity');
  f.identify();
  const source = f.messages.find(item => item.snapshot).snapshot;
  assert.equal(source.track.title,'A song'); assert.equal(source.status,'playing');
  assert.equal(source.position,12); assert.equal(source.sourceName,'YouTube Music');
  assert.ok(source.capabilities.includes('next')); assert.ok(!source.capabilities.includes('seek'));
  const command = changes => ({version:1,type:'command',requestID:'request',sessionID:'session',trackID:source.track.id,command:'pause',...changes});
  assert.equal((await f.send(command())).success,true); assert.equal(f.media.paused,true);
  assert.equal((await f.send(command({command:'play'}))).success,true); assert.equal(f.media.paused,false);
  assert.equal((await f.send(command({command:'next'}))).success,true); assert.equal(f.nextClicks,1);
  assert.equal((await f.send(command({sessionID:'other'}))).success,false);
  assert.equal((await f.send(command({trackID:'stale'}))).success,false);
  assert.equal(await f.send(command({command:'seek'})),undefined);
  assert.equal(await f.send(command(),{id:'untrusted'}),undefined);
  f.identify({trackID:'new-track',title:'New track',artworkURL:'https://i.ytimg.com/vi/new/cover.jpg'});
  assert.equal((await f.send(command({command:'previous'}))).success,false); assert.equal(f.previousClicks,0);
  const changed = f.messages.filter(item => item.snapshot).at(-1).snapshot;
  assert.equal(changed.track.title,'New track'); assert.equal(changed.track.artworkURL,'https://i.ytimg.com/vi/new/cover.jpg');
  const generic = fixture('soundcloud.com'); generic.identify();
  const genericSnapshot = generic.messages.find(item => item.snapshot).snapshot;
  assert.equal(genericSnapshot.sourceName,'SoundCloud'); assert.equal(genericSnapshot.track.artworkOrigin,'https://soundcloud.com');
  assert.equal(genericSnapshot.capabilities.join(','),'play,pause','Generic sites do not invent skip controls');
  const protectedPlayer = fixture('music.example.com',false); protectedPlayer.identify();
  const readOnly = protectedPlayer.messages.find(item => item.snapshot).snapshot;
  assert.equal(readOnly.track.title,'A song'); assert.equal(readOnly.capabilities.length,0);
  assert.equal(readOnly.position,null,'Do not invent timeline for protected media');
  // The page-world reader must work with public metadata even when YouTube's
  // private website player method is absent.
  let pageMessage;
  const pageContext = {window:{postMessage:value => pageMessage=value},location:{hostname:'music.youtube.com',origin:'https://music.youtube.com'},
    navigator:{mediaSession:{metadata:{title:'Real title',artist:'Real artist',album:'Album',artwork:[{src:'https://i.ytimg.com/cover.jpg'}]},playbackState:'playing'}},
    document:{querySelectorAll:() => [f.media],querySelector:() => null,addEventListener(){}},setInterval(){},console};
  vm.runInNewContext(fs.readFileSync('BrowserExtension/NochBrowserExtension/page-identity.js','utf8'),pageContext);
  assert.equal(pageMessage.title,'Real title'); assert.equal(pageMessage.artworkURL,'https://i.ytimg.com/cover.jpg');
  assert.ok(pageMessage.trackID.startsWith('web:'),'Stable metadata identity without getVideoData');
  console.log('Adapter checks passed: public metadata fallback, generic sites, real artwork, read-only sources, origin validation and targeted commands.');
})().catch(error => {console.error(error);process.exitCode=1;});
