const input = document.querySelector('#upload');
const status = document.querySelector('#status');
const list = document.querySelector('#files');
const dialog = document.querySelector('dialog');
const preview = document.querySelector('#preview');
const login = document.querySelector('#login');
const library = document.querySelector('#library');
const sidebar = document.querySelector('#sidebar');
const search = document.querySelector('#search');
const viewTitle = document.querySelector('#view-title');
const resultCount = document.querySelector('#result-count');
const empty = document.querySelector('#empty');
const filters = [...document.querySelectorAll('[data-filter]')];
let files = [];
let filter = 'video';
const viewLabels = { all: 'All files', image: 'Photos', video: 'Movies' };
const thumbnails = new Map();
const pendingThumbnails = new Map();
const thumbnailQueue = new Set();
let activeThumbnails = 0;
const thumbnailObserver = new IntersectionObserver(entries => {
  for (const { target, isIntersecting } of entries) {
    if (!isIntersecting) continue;
    thumbnailObserver.unobserve(target);
    thumbnailQueue.add(target);
  }
  loadVisibleThumbnails();
});

function showSession(signedIn) {
  login.hidden = signedIn;
  library.hidden = !signedIn;
  sidebar.hidden = !signedIn;
  if (!signedIn) {
    files = [];
    list.replaceChildren();
    search.value = '';
    thumbnails.clear();
    thumbnailQueue.clear();
    thumbnailObserver.disconnect();
    for (const { cancel } of pendingThumbnails.values()) cancel();
    pendingThumbnails.clear();
    if (dialog.open) dialog.close();
  }
}

async function api(url, options) {
  const result = await fetch(url, options);
  const data = await result.json();
  if (!result.ok) {
    if (result.status === 401) showSession(false);
    throw Object.assign(new Error(data.error), { status: result.status });
  }
  return data;
}

function fileURL(file, options = {}) {
  return '/api/file?' + new URLSearchParams({ name: file.name, id: file.id, ...options });
}

function showPreview(file, startPlayback = false) {
  const kind = file.type.split('/')[0];
  const media = document.createElement(kind === 'image' ? 'img' : kind);
  media.controls = true;
  if (kind === 'image') media.alt = file.name;
  if (kind === 'video') {
    media.playsInline = true;
    media.preload = 'metadata';
  }
  media.addEventListener('error', () => {
    if (!dialog.open || !preview.contains(media)) return;
    const message = document.createElement('p');
    message.textContent = 'This browser could not play the original file. Try another browser or download it to play on your device.';
    const download = document.createElement('a');
    download.textContent = 'Download original';
    download.href = fileURL(file, { download: '1' });
    preview.replaceChildren(message, download);
  });
  document.querySelector('#preview-title').textContent = file.name;
  preview.replaceChildren(media);
  dialog.showModal();
  media.src = fileURL(file);
  if (startPlayback && kind !== 'image') media.play().catch(() => {});
}

dialog.addEventListener('close', () => {
  const media = preview.querySelector('video, audio');
  if (media) {
    media.pause();
    media.removeAttribute('src');
    media.load();
  }
  preview.replaceChildren();
});

function sizeLabel(size) {
  if (size < 1000) return size + ' B';
  if (size < 1e6) return (size / 1000).toFixed(1) + ' KB';
  if (size < 1e9) return (size / 1e6).toFixed(1) + ' MB';
  return (size / 1e9).toFixed(1) + ' GB';
}

function filenameTokens(name) {
  return name.normalize('NFKC').toLowerCase().split(/[^\p{L}\p{M}\p{N}]+/u).filter(Boolean);
}

function mediaCard(file) {
  const kind = file.type.split('/')[0];
  const row = document.createElement('li');
  row.className = 'card';

  const poster = document.createElement('button');
  poster.type = 'button';
  poster.className = 'poster';
  poster.setAttribute('aria-label', (kind === 'image' ? 'View ' : 'Play ') + file.name);
  poster.addEventListener('click', () => showPreview(file, true));
  const glyph = document.createElement('span');
  glyph.className = 'play-glyph';
  glyph.textContent = kind === 'image' ? '▧' : '▶';
  glyph.setAttribute('aria-hidden', 'true');
  poster.append(glyph);

  if (kind === 'image') {
    const image = document.createElement('img');
    image.alt = '';
    image.loading = 'lazy';
    image.src = fileURL(file);
    poster.prepend(image);
  } else {
    const format = document.createElement('span');
    format.className = 'format';
    format.textContent = file.name.split('.').at(-1).toUpperCase();
    poster.append(format);
    if (thumbnails.has(file.id)) {
      const thumbnail = thumbnails.get(file.id);
      if (thumbnail) poster.prepend(thumbnail);
    } else {
      poster.dataset.id = file.id;
      poster.dataset.src = fileURL(file);
      thumbnailObserver.observe(poster);
    }
  }

  const details = document.createElement('div');
  details.className = 'card-info';
  const name = document.createElement('span');
  name.className = 'filename';
  name.textContent = file.name;
  details.append(name, fileDetails(file));
  row.append(poster, details);
  return row;
}

function fileDetails(file) {
  const details = document.createElement('div');
  const size = document.createElement('span');
  const download = document.createElement('a');
  details.className = 'file-details';
  size.textContent = sizeLabel(file.size);
  download.textContent = 'Download';
  download.href = fileURL(file, { download: '1' });
  details.append(size, download);
  return details;
}

function fileRow(file) {
  const row = document.createElement('li');
  const canPreview = /^(image|audio|video)\//.test(file.type);
  const name = document.createElement(canPreview ? 'button' : 'span');
  row.className = 'file-row';
  name.className = 'filename';
  name.textContent = file.name;
  if (canPreview) {
    name.type = 'button';
    name.addEventListener('click', () => showPreview(file));
  }
  row.append(name, fileDetails(file));
  return row;
}

function drawThumbnail(src) {
  const video = document.createElement('video');
  video.muted = true;
  video.playsInline = true;
  video.preload = 'metadata';
  let finish;
  let settled = false;
  const result = new Promise(resolve => {
    const timer = setTimeout(() => finish(null), 6000);
    finish = thumbnail => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      video.removeAttribute('src');
      video.load();
      resolve(thumbnail);
    };
    video.addEventListener('error', () => finish(null), { once: true });
    video.addEventListener('loadedmetadata', () => {
      if (!video.videoWidth || !Number.isFinite(video.duration) || video.duration <= 0) return finish(null);
      video.currentTime = Math.min(1, video.duration / 2);
    }, { once: true });
    video.addEventListener('seeked', () => {
      const thumbnail = document.createElement('canvas');
      const scale = Math.min(1, 420 / Math.max(video.videoWidth, video.videoHeight));
      thumbnail.width = Math.max(1, Math.round(video.videoWidth * scale));
      thumbnail.height = Math.max(1, Math.round(video.videoHeight * scale));
      try {
        thumbnail.getContext('2d').drawImage(video, 0, 0, thumbnail.width, thumbnail.height);
        finish(thumbnail);
      } catch {
        finish(null);
      }
    }, { once: true });
    video.src = src;
  });
  return { result, cancel: () => finish(null) };
}

async function loadVisibleThumbnails() {
  while (activeThumbnails < 2 && thumbnailQueue.size) {
    const [poster] = thumbnailQueue;
    thumbnailQueue.delete(poster);
    if (!poster.isConnected) continue;
    const { id, src } = poster.dataset;
    if (thumbnails.has(id)) {
      const thumbnail = thumbnails.get(id);
      if (thumbnail) poster.prepend(thumbnail);
      continue;
    }
    const pending = pendingThumbnails.get(id);
    if (pending) {
      pending.result.then(thumbnail => {
        if (thumbnail && poster.isConnected) poster.prepend(thumbnail);
      });
      continue;
    }
    activeThumbnails += 1;
    const job = drawThumbnail(src);
    pendingThumbnails.set(id, job);
    job.result.then(thumbnail => {
      if (pendingThumbnails.get(id) === job) {
        pendingThumbnails.delete(id);
        if (thumbnails.size >= 48) thumbnails.delete(thumbnails.keys().next().value);
        thumbnails.set(id, thumbnail);
        if (thumbnail && poster.isConnected) poster.prepend(thumbnail);
      }
      activeThumbnails -= 1;
      loadVisibleThumbnails();
    });
  }
}

function render() {
  const terms = filenameTokens(search.value);
  const visibleFiles = files.filter(file => {
    if (filter !== 'all' && !file.type.startsWith(filter + '/')) return false;
    const title = filenameTokens(file.name).join(' ');
    return terms.every(term => title.includes(term));
  });
  thumbnailObserver.disconnect();
  thumbnailQueue.clear();
  viewTitle.textContent = viewLabels[filter];
  const searchLabel = 'Search ' + viewLabels[filter].toLowerCase();
  search.placeholder = searchLabel;
  search.setAttribute('aria-label', searchLabel);
  resultCount.textContent = visibleFiles.length + (visibleFiles.length === 1 ? ' result' : ' results');
  list.className = filter === 'all' ? 'file-list' : 'gallery';
  list.replaceChildren(...visibleFiles.map(filter === 'all' ? fileRow : mediaCard));
  empty.hidden = visibleFiles.length > 0;
  empty.textContent = terms.length ? 'No files match your search.' : 'No ' + viewLabels[filter].toLowerCase() + ' yet.';
}

search.addEventListener('input', render);

async function refresh() {
  ({ files } = await api('/api/files'));
  render();
}

for (const button of filters) button.addEventListener('click', () => {
  filter = button.dataset.filter;
  for (const option of filters) option.setAttribute('aria-pressed', String(option === button));
  render();
});

login.addEventListener('submit', async event => {
  event.preventDefault();
  const button = login.querySelector('button');
  const data = Object.fromEntries(new FormData(login));
  button.disabled = true;
  status.textContent = 'Signing in…';
  try {
    await api('/api/login', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data),
    });
    login.reset();
    showSession(true);
    await refresh();
    status.textContent = '';
  } catch (error) {
    status.textContent = error.message;
  } finally {
    button.disabled = false;
  }
});

document.querySelector('#logout').addEventListener('click', async () => {
  try {
    await api('/api/logout', { method: 'POST' });
    showSession(false);
    status.textContent = '';
  } catch (error) {
    status.textContent = error.message;
  }
});

function uploadFile(file) {
  return new Promise((resolve, reject) => {
    const request = new XMLHttpRequest();
    const label = file.name;
    request.open('PUT', '/api/file?' + new URLSearchParams({ name: label }));
    request.upload.addEventListener('progress', event => {
      if (event.lengthComputable) status.textContent = 'Uploading ' + label + ' · ' + Math.floor(event.loaded / event.total * 100) + '%';
    });
    request.upload.addEventListener('load', () => {
      status.textContent = 'Saving ' + label + '…';
    });
    request.addEventListener('load', () => {
      if (request.status === 401) showSession(false);
      if (request.status >= 200 && request.status < 300) return resolve(request.response);
      reject(new Error(request.response?.error ?? 'Upload failed.'));
    });
    request.addEventListener('error', () => reject(new Error('Connection interrupted.')));
    request.responseType = 'json';
    request.send(file);
  });
}

input.addEventListener('change', async () => {
  const selected = [...input.files];
  input.disabled = true;
  const messages = [];
  for (const file of selected) {
    status.textContent = 'Uploading ' + file.name + '…';
    try {
      await uploadFile(file);
    } catch (error) {
      messages.push(file.name + ': ' + error.message);
    }
    if (library.hidden) break;
  }
  input.disabled = false;
  input.value = '';
  try {
    if (!library.hidden) await refresh();
    status.textContent = messages.length ? messages.join(' ') : 'Upload complete.';
  } catch (error) {
    status.textContent = error.message;
  }
});

try {
  await api('/api/session');
  showSession(true);
  await refresh();
  status.textContent = '';
} catch (error) {
  if (error.status === 401) status.textContent = '';
  else status.textContent = error.message;
}
