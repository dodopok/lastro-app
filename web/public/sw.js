// Mostra o aviso que o servidor mandou e abre a tela certa no toque. Não guarda nada.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (e) => e.waitUntil(self.clients.claim()));
self.addEventListener("push", (e) => {
  let n = {};
  try { n = e.data.json().notification; } catch { /* mostra o texto padrão */ }
  e.waitUntil(self.registration.showNotification(n.title ?? "Lastro", { body: n.body ?? "", tag: n.tag, lang: "pt-BR", icon: "/icon-180.png", data: { to: n.navigate } }));
});
self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  const to = new URL(e.notification.data?.to ?? "/", self.location.origin);
  if (to.origin !== self.location.origin) return;
  e.waitUntil((async () => {
    const [open] = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    if (!open) return self.clients.openWindow(to.href);
    open.postMessage({ go: to.hash });
    return open.focus();
  })());
});
