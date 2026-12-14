import './build.mjs';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { Readable } from 'node:stream';
import { handleOrders } from '../api/orders.mjs';

const port = Number(process.env.PORT || 3000);
const origin = `http://127.0.0.1:${port}`;
const mimeTypes = {
  html: 'text/html; charset=utf-8', js: 'text/javascript; charset=utf-8',
  json: 'application/json; charset=utf-8',
  css: 'text/css; charset=utf-8', jpg: 'image/jpeg', txt: 'text/plain; charset=utf-8',
};

async function notFound(incoming, outgoing) {
  const page = await readFile(new URL('../dist/404.html', import.meta.url));
  outgoing.writeHead(404, { 'Content-Type': mimeTypes.html, 'Cache-Control': 'no-store' });
  outgoing.end(incoming.method === 'HEAD' ? undefined : page);
}

createServer(async (incoming, outgoing) => {
  try {
    const url = new URL(incoming.url, origin);
    outgoing.setHeader('Referrer-Policy', 'no-referrer');
    outgoing.setHeader('X-Content-Type-Options', 'nosniff');
    if (url.pathname === '/api/orders') {
      const options = { method: incoming.method, headers: incoming.headers };
      if (!['GET', 'HEAD'].includes(incoming.method)) {
        options.body = Readable.toWeb(incoming);
        options.duplex = 'half';
      }
      const result = await handleOrders(new Request(url, options));
      outgoing.writeHead(result.status, Object.fromEntries(result.headers));
      return outgoing.end(Buffer.from(await result.arrayBuffer()));
    }

    if (!['GET', 'HEAD'].includes(incoming.method)) {
      outgoing.writeHead(405, { Allow: 'GET, HEAD' });
      return outgoing.end();
    }
    const path = url.pathname === '/' ? '/index.html' : url.pathname;
    if (!/^\/(?:vendor\/)?[a-z0-9-]+\.(?:html|js|css|jpg|txt|json)$/.test(path)) {
      return await notFound(incoming, outgoing);
    }
    const file = await readFile(new URL(`../dist${path}`, import.meta.url));
    outgoing.writeHead(200, { 'Content-Type': mimeTypes[path.split('.').pop()], 'Cache-Control': 'no-store' });
    outgoing.end(incoming.method === 'HEAD' ? undefined : file);
  } catch (error) {
    if (error.code === 'ENOENT') return await notFound(incoming, outgoing);
    outgoing.writeHead(500);
    outgoing.end('No se pudo atender la solicitud.');
  }
}).listen(port, '127.0.0.1', () => console.log(`A Punto · ${origin}`));
