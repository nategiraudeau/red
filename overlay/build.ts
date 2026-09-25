import { compile } from 'sass';
import { buildWebView } from '../scripts/webview.ts';

await buildWebView({ root: import.meta.dir, entry: 'src/main.ts', name: 'overlay', port: 5174, compile });
