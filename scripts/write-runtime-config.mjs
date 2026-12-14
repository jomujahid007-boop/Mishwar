import { writeFile } from 'node:fs/promises';
const url = process.env.MISHWAR_SUPABASE_URL || '';
const key = process.env.MISHWAR_SUPABASE_PUBLISHABLE_KEY || '';
if (url && !/^https:\/\/[a-z0-9-]+\.supabase\.co\/?$/i.test(url)) throw new Error('MISHWAR_SUPABASE_URL must be a Supabase HTTPS project URL');
const config = { supabaseUrl: url.replace(/\/$/, ''), publishableKey: key };
await writeFile(new URL('../public/runtime-config.js', import.meta.url), 'window.MISHWAR_CONFIG = ' + JSON.stringify(config) + ';\n', 'utf8');
if (!url || !key) console.warn('Mishwar backend is not configured; live catalog/auth features remain unavailable.');
