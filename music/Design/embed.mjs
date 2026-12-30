// Writes the bare, control-free page the music app shows, from the figure and the Hairline kernel.
//   node embed.mjs <hairline-create skill folder>
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
const here = import.meta.dirname, kernel = readFileSync(join(process.argv[2], 'kernel.js'), 'utf8'), figure = readFileSync(join(here, 'turntable.js'), 'utf8');
writeFileSync(join(here, '../Music/turntable.html'), `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<style>
:root{color-scheme:light dark;--hairline-plate:#ffffff;--hairline-lo:#cfcfd4;--hairline-mid:#9a9aa1;--hairline-edge:#55555c;--hairline-hi:#eb1a38;--hairline-stroke:1.2}
@media (prefers-color-scheme:dark){:root{--hairline-plate:#000000;--hairline-lo:#3c3c40;--hairline-mid:#6c6c72;--hairline-edge:#a6a6ac;--hairline-hi:#ff3854}}
html,body{margin:0;height:100%;background:var(--hairline-plate);overflow:hidden;-webkit-user-select:none;touch-action:none}
#stage{position:absolute;left:50%;top:50%;width:min(132vw,190vh);transform:translate(-50%,-50%)}
</style><div id="stage"></div>
<script>${kernel}</script>
<script>
window.hairline=f=>{HL.inject(document);const stage=document.getElementById('stage');
stage.setAttribute('data-hairline',f.name);stage.setAttribute('role','img');stage.setAttribute('aria-label',f.means);
f.mount({stage,svg:HL.mk('svg',{viewBox:'0 0 400 320','aria-hidden':'true'},stage),read:{textContent:''}},f.range[1]);};
</script><script type="module">${figure}</script>`);
