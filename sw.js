self.addEventListener('push', event => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) {}
  event.waitUntil(self.registration.showNotification(data.title || 'Pelada Online 2027', {
    body: data.body || 'Há uma atualização na lista da pelada.',
    tag: data.tag || 'pelada-update',
    data: { url: data.url || '/' },
    renotify: true
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const target = new URL(event.notification.data?.url || '/', self.location.origin).href;
  event.waitUntil((async () => {
    const opened = await clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of opened) {
      if (client.url.startsWith(self.location.origin) && 'focus' in client) {
        await client.focus();
        return;
      }
    }
    if (clients.openWindow) await clients.openWindow(target);
  })());
});