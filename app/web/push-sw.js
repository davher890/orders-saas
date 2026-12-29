// Alerts for the staff with the phone locked. Only the staff app registers it (device_web.dart).
// Its scope includes the pages of the customers, so it must never have a `fetch` handler or a
// cache: without them, it does not touch any page.
'use strict';

// Alerts that were sent before it was renamed carry `/entrar`, which leads here too.
const ENTRANCE = '/login';

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => event.waitUntil(show(event.data)));

// Always shows something: browsers withdraw the permission after pushes that show nothing.
async function show(data) {
  try {
    const { notification } = data.json();
    const { title, body, tag, navigate, lang } = notification;
    if (typeof title !== 'string' || !title) throw new TypeError('No title');
    await self.registration.showNotification(title, options({
      body: typeof body === 'string' ? body : '',
      // The one of the same task is replaced, and sounds again.
      tag: typeof tag === 'string' && tag ? tag : 'alert',
      url: ownAddress(navigate),
      lang: lang === 'en' ? 'en' : 'es',
    }));
  } catch (_) {
    await self.registration.showNotification('Tienes un aviso', options({
      body: 'Abre Pedidos para verlo.',
      tag: 'alert',
      url: ENTRANCE,
      lang: 'es',
    }));
  }
}

function options({ body, tag, url, lang }) {
  return {
    body, tag, renotify: true, silent: false, lang, dir: 'ltr',
    icon: '/icons/Icon-192.png',
    data: { url },
  };
}

// Never leaves this site, whatever the payload says.
function ownAddress(address) {
  if (typeof address !== 'string') return ENTRANCE;
  try {
    const url = new URL(address, self.location.origin);
    if (url.origin === self.location.origin) return url.pathname + url.search + url.hash;
  } catch (_) {}
  return ENTRANCE;
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(open(ownAddress(event.notification.data?.url)));
});

async function open(url) {
  const [staff] = await staffPages();
  if (staff) {
    try {
      // As it is: there may be something half written.
      return await staff.focus();
    } catch (_) {}
  }
  return self.clients.openWindow(url);
}

async function staffPages() {
  const pages = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  return pages.filter((page) => isStaff(new URL(page.url).pathname));
}

// Neither the public page nor those of the customers. See lib/shared/side.dart.
function isStaff(path) {
  return path !== '/' && !/^\/(t|landing)(\/|\.html|$)/.test(path);
}

// The browser has changed the address of this phone. Only the app can tell the server: now if it
// is open, or the next time it starts.
self.addEventListener('pushsubscriptionchange', (event) => event.waitUntil(renew(event)));

async function renew(event) {
  try {
    const old = event.oldSubscription;
    if (!event.newSubscription && old) {
      await self.registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: old.options.applicationServerKey,
      });
    }
  } catch (_) {}
  for (const page of await staffPages()) page.postMessage('push-changed');
}
