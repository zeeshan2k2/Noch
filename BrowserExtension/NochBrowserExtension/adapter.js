(() => {
  if (globalThis.__nochyAdapterInstalled) return;
  globalThis.__nochyAdapterInstalled = true;
  const sessionID = crypto.randomUUID();
  let sequence = 0, identity = null, identityAt = 0, timer, lastJSON = '', lastSent = 0;
  const mediaElement = () => {
    const elements = [...document.querySelectorAll('video,audio')];
    return elements.find(item => !item.paused && !item.ended) || elements.find(item => item.currentSrc);
  };
  const youtube = ['music.youtube.com', 'www.youtube.com'].includes(location.hostname);
  const sourceName = ({'music.youtube.com':'YouTube Music', 'www.youtube.com':'YouTube',
    'open.spotify.com':'Spotify Web', 'soundcloud.com':'SoundCloud', 'music.apple.com':'Apple Music Web'})[location.hostname] || location.hostname;
  function button(command) {
    if (!youtube) return null;
    const selector = location.hostname === 'music.youtube.com'
      ? `ytmusic-player-bar .${command === 'next' ? 'next' : 'previous'}-button`
      : (command === 'next' ? '.ytp-next-button' : '.ytp-prev-button');
    const element = document.querySelector(selector);
    return element && !element.disabled && element.getAttribute('aria-disabled') !== 'true' ? element : null;
  }
  const finite = value => Number.isFinite(value) && value >= 0 ? value : null;
  function read() {
    if (!identity || Date.now() - identityAt > 4500) return null;
    const media = mediaElement();
    if (identity.source && identity.source !== media?.currentSrc) return null;
    const capabilities = [];
    if (media) capabilities.push('play', 'pause');
    for (const command of ['previous', 'next']) if (button(command)) capabilities.push(command);
    let artworkURL = null;
    try { const url = new URL(identity.artworkURL, location.href); if (identity.artworkURL && url.protocol === 'https:') artworkURL = url.href; } catch {}
    return {version:1, sessionID, sequence:sequence + 1, sourceName,
      track:{id:identity.trackID, title:identity.title, artist:identity.artist, artworkURL, artworkOrigin:location.origin},
      status:media ? (media.error ? 'unavailable' : media.paused || media.ended ? 'paused' : media.readyState < 3 ? 'buffering' : 'playing')
        : (identity.playbackState === 'playing' ? 'playing' : 'paused'),
      position:media ? finite(media.currentTime) : null,
      duration:media?.duration > 0 ? finite(media.duration) : null, capabilities};
  }
  async function publish(force = false) {
    const snapshot = read(), json = JSON.stringify(snapshot && {...snapshot, sequence:0});
    if (!force && json === lastJSON && Date.now() - lastSent < 3000) return;
    lastJSON = json; lastSent = Date.now();
    if (snapshot) snapshot.sequence = ++sequence;
    try { await chrome.runtime.sendMessage({type:'source', snapshot, sessionID}); } catch {}
  }
  const schedule = () => { clearTimeout(timer); timer = setTimeout(() => publish(), 120); };
  window.addEventListener('message', event => {
    const value = event.data;
    if (event.source !== window || event.origin !== location.origin || !value || value.type !== 'nochy.identity' || value.version !== 1 ||
      !['trackID', 'title', 'artist', 'artworkURL', 'source', 'playbackState'].every(key => typeof value[key] === 'string') ||
      !value.trackID || value.trackID.length > 512 || !value.title || value.title.length > 2048 || value.artist.length > 2048 ||
      value.artworkURL.length > 4096 || value.source.length > 8192 || !['none','paused','playing'].includes(value.playbackState)) return;
    identity = {trackID:value.trackID, title:value.title, artist:value.artist, artworkURL:value.artworkURL, source:value.source, playbackState:value.playbackState};
    identityAt = Date.now(); schedule();
  });
  for (const event of ['play','pause','playing','waiting','durationchange','loadedmetadata','emptied','ended','error','seeked']) document.addEventListener(event, schedule, true);
  setInterval(() => publish(), 2000);
  document.addEventListener('visibilitychange', () => publish(true));
  chrome.runtime.onMessage.addListener((request, sender, respond) => {
    if (sender.id !== chrome.runtime.id || request?.version !== 1) return;
    if (request.type === 'refresh') { publish(true); respond({success:true}); return; }
    if (request.type !== 'command' || !['play','pause','previous','next'].includes(request.command)) return;
    (async () => {
      try {
        const snapshot = read(), media = mediaElement();
        if (!snapshot || request.sessionID !== sessionID || request.trackID !== snapshot.track.id) throw Error('The source track changed.');
        if (!snapshot.capabilities.includes(request.command)) throw Error('This player does not expose that control.');
        if (request.command === 'play') await media.play();
        else if (request.command === 'pause') media.pause();
        else { const target = button(request.command); if (!target) throw Error('Control unavailable.'); target.click(); }
        respond({success:true}); setTimeout(() => publish(true), 180);
      } catch (error) { respond({success:false, error:String(error.message).slice(0,512)}); }
    })();
    return true;
  });
  publish();
})();
