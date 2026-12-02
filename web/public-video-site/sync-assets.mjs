import { copyFile, mkdir, readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
const root = fileURLToPath(new URL('.', import.meta.url));
await mkdir(`${root}dist/share`, {recursive:true});
for (const file of ['index.html','share.js','share.css']) await copyFile(`${root}../share/${file}`,`${root}dist/share/${file}`);
await copyFile(`${root}../config.js`,`${root}dist/config.js`);
await copyFile(`${root}../_headers`,`${root}dist/_headers`);
const html = await readFile(`${root}dist/share/index.html`,'utf8');
await writeFile(`${root}dist/index.html`,html.replace('./share.css','./share/share.css').replace('../config.js','./config.js').replace('./share.js','./share/share.js'));
