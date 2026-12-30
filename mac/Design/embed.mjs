// Writes the bare, control-free pages the Mac app shows, from the same kernel and figures.
//   node embed.mjs <hairline-create skill folder>
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
const skill = process.argv[2];
const here = import.meta.dirname;
const kernel = readFileSync(join(skill, 'kernel.js'), 'utf8');
for (const name of ['sleeves', 'tin']) {
  const figure = readFileSync(join(here, name + '.js'), 'utf8');
  writeFileSync(join(here, '../PersonalLibraryMac/Resources', name + '.html'), `<!doctype html><meta charset="utf-8">
<style>
:root{color-scheme:dark;--hairline-plate:#272727;--hairline-lo:#4c4c4f;--hairline-mid:#77777c;--hairline-edge:#a6a6ab;--hairline-hi:#f5f5f7;--hairline-stroke:1.1}
html,body{margin:0;height:100%;background:#272727;overflow:hidden;cursor:default}
body{display:grid;place-items:center}#stage{width:min(100vw,125vh)}
</style><div id="stage"></div>
<script>${kernel}</script>
<script>
window.hairline=f=>{HL.inject(document);const stage=document.getElementById('stage');
stage.setAttribute('data-hairline',f.name);stage.setAttribute('role','img');stage.setAttribute('aria-label',f.means);
f.mount({stage,svg:HL.mk('svg',{viewBox:'0 0 400 320','aria-hidden':'true'},stage),read:{textContent:''}},f.range[1]);};
</script><script type="module">${figure}</script>`);
}
