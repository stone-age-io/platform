// Stone Age Service Worker
// Grug say: I do nothing. No caching = No bugs.
// No fetch listener on purpose, not even an empty one: with one, the browser
// may have to start this worker before it can load a page.
self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(clients.claim());
});
