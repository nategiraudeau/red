import { compile } from 'sass';
import { buildWebView } from '../scripts/webview.ts';

await buildWebView({ root: import.meta.dir, entry: 'src/main.tsx', name: 'editor', port: 5173, compile });
