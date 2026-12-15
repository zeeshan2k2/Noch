// Runs in the selected page. Read public Media Session metadata first; optional
// YouTube identity is an enhancement, never a requirement for showing a song.
(() => {
  if (window.__nochyIdentityInstalled) return;
  window.__nochyIdentityInstalled = true;
  const fingerprint = value => {
    let hash = 2166136261;
    for (const char of value) hash = Math.imul(hash ^ char.charCodeAt(0), 16777619);
    return (hash >>> 0).toString(16);
  };
  function publishIdentity() {
    try {
      const elements = [...document.querySelectorAll('video,audio')];
      const media = elements.find(item => !item.paused && !item.ended) || elements.find(item => item.currentSrc);
      const metadata = navigator.mediaSession?.metadata;
      const youtube = ['music.youtube.com', 'www.youtube.com'].includes(location.hostname)
        ? document.querySelector('#movie_player')?.getVideoData?.() : null;
      const hasYouTubeID = /^[A-Za-z0-9_-]{11}$/.test(youtube?.video_id);
      // Metadata and its artwork are taken together, never mixed across tracks.
      const title = String(metadata?.title || youtube?.title || (media ? document.title : '')).trim().slice(0, 2048);
      if (!title || (!metadata && !media)) return;
      const artist = String(metadata?.artist || youtube?.author || location.hostname).slice(0, 2048);
      const album = String(metadata?.album || '').slice(0, 2048);
      const trackID = hasYouTubeID && (!metadata?.title || metadata.title.trim() === youtube.title?.trim())
        ? youtube.video_id : `web:${fingerprint(location.origin + '\u001f' + title + '\u001f' + artist + '\u001f' + album)}`;
      const artworkURL = metadata?.artwork?.at(-1)?.src ||
        (hasYouTubeID && !metadata ? `https://i.ytimg.com/vi/${youtube.video_id}/hqdefault.jpg` : '');
      window.postMessage({type:'nochy.identity', version:1, trackID, title, artist,
        artworkURL: String(artworkURL).slice(0, 4096), source: String(media?.currentSrc || '').slice(0, 8192),
        playbackState: navigator.mediaSession?.playbackState || 'none'}, location.origin);
    } catch { /* No usable session yet. */ }
  }
  setInterval(publishIdentity, 1000);
  for (const event of ['loadedmetadata', 'playing', 'pause', 'emptied']) document.addEventListener(event, publishIdentity, true);
  publishIdentity();
})();
