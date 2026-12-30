/* Karo Online — offline cache v2.
   Page: pehle internet (3.5 sec tak), na mile to aakhri saved copy. Baaki files: pehle cache. */
const C='ko-v2', T=3500;
const CORE=['./','index.html','bill.html','icon.png','version.json'];
self.addEventListener('install',e=>{ self.skipWaiting(); e.waitUntil(caches.open(C).then(c=>Promise.all(CORE.map(u=>c.add(new Request(u,{cache:'reload'})).catch(()=>{}))))); });
self.addEventListener('activate',e=>{ e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim())); });
const key=u=>{ const x=new URL(u); return x.origin+x.pathname; };   // ?v=… alag ho to bhi ek hi copy
self.addEventListener('fetch',e=>{ const r=e.request; if(r.method!=='GET') return; const u=new URL(r.url);
  if(u.hostname.endsWith('supabase.co')) return;
  const page=r.mode==='navigate'||u.pathname.endsWith('.html')||u.pathname.endsWith('/')||u.pathname.endsWith('version.json');
  if(page&&u.origin===location.origin){
    e.respondWith(new Promise(res=>{ let done=false;
      const fall=async()=>{ const c=await caches.open(C); return (await c.match(key(r.url)))||(await c.match(r,{ignoreSearch:true}))||(await c.match(new URL('index.html',self.registration.scope).href)); };
      const tm=setTimeout(()=>{ fall().then(m=>{ if(m&&!done){ done=true; res(m); } }); },T);
      fetch(r).then(n=>{ if(n&&n.ok){ const cp=n.clone(); caches.open(C).then(c=>c.put(key(r.url),cp)); } if(!done){ done=true; clearTimeout(tm); res(n); } })
        .catch(()=>{ clearTimeout(tm); fall().then(m=>{ if(!done){ done=true; res(m||new Response('<h3 style="font-family:sans-serif;padding:30px">Internet nahi hai — ek baar net se kholein</h3>',{headers:{'content-type':'text/html'}})); } }); });
    })); return; }
  e.respondWith(caches.match(r).then(m=>m||fetch(r).then(n=>{ if(n.ok&&(u.origin===location.origin||/jsdelivr|cdnjs|unpkg|fonts\.|gstatic/.test(u.hostname))){ const cp=n.clone(); caches.open(C).then(c=>c.put(r,cp)); } return n; })));
});
