import { watch } from 'node:fs';
import { join } from 'node:path';

type WebView = {
  root: string;
  entry: string;
  name: string;
  port: number;
  compile: (path: string) => { css: string };
};

export async function buildWebView({ root, entry, name, port, compile }: WebView) {
  const serve = process.argv.includes('--serve');
  async function bundle() {
    const result = await Bun.build({
      entrypoints: [join(root, entry)],
      target: 'browser',
      // Local WKWebViews require a classic script, with no file:// module imports.
      format: 'iife',
      naming: `${name}.[ext]`,
      minify: !serve,
      define: { '__RED_DEV__': String(serve), 'process.env.NODE_ENV': JSON.stringify(serve ? 'development' : 'production') },
      plugins: [{
        name: 'scss',
        setup(build) {
          build.onLoad({ filter: /\.scss$/ }, ({ path }) => ({
            contents: compile(path).css,
            loader: 'css',
          }));
        },
      }],
    });
    if (!result.success) throw new AggregateError(result.logs, `${name} build failed`);
    const assets = new Map<string, Blob>();
    for (const output of result.outputs) assets.set(`/${output.path.split('/').pop()}`, output);
    let html = await Bun.file(join(root, 'public/index.html')).text();
    if (serve) {
      html = html.replace(/<meta http-equiv="Content-Security-Policy"[^>]*>/, '')
        .replace('</body>', '<script>new EventSource("/events").onmessage=()=>location.reload()</script></body>');
    }
    assets.set('/index.html', new Blob([html], { type: 'text/html' }));
    return assets;
  }

  let assets = await bundle();
  if (!serve) {
    for (const [path, asset] of assets) await Bun.write(join(root, 'dist', path.slice(1)), asset);
    console.log(`Built ${name}: ${[...assets.keys()].join(', ')}`);
    return;
  }

  const clients = new Set<ReadableStreamDefaultController>();
  const server = Bun.serve({
    hostname: '127.0.0.1',
    port: Number(process.env.PORT ?? port),
    fetch(request) {
      const path = new URL(request.url).pathname;
      if (path === '/events') {
        let client: ReadableStreamDefaultController;
        return new Response(new ReadableStream({
          start(controller) { client = controller; clients.add(client); controller.enqueue(': connected\n\n'); },
          cancel() { clients.delete(client); },
        }), { headers: { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' } });
      }
      const asset = assets.get(path === '/' ? '/index.html' : path);
      return asset ? new Response(asset, { headers: { 'Cache-Control': 'no-store' } }) : new Response('Not found', { status: 404 });
    },
    idleTimeout: 0,
  });
  // Serialize rebuilds so a slow build cannot overwrite a newer one.
  let pending = Promise.resolve();
  let timer: ReturnType<typeof setTimeout>;
  for (const directory of ['src', 'public']) watch(join(root, directory), { recursive: true }, () => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      pending = pending.then(async () => {
        assets = await bundle();
        for (const client of clients) client.enqueue('data: reload\n\n');
      }).catch(error => console.error(error));
    }, 75);
  });
  console.log(`${name} development server: ${server.url}`);
}
