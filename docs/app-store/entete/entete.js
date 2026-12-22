// Images d'en-tête App Store (page produit et résultats de recherche), à partir des écrans bruts iPhone.
// Usage : node entete.js   (écrit entete/{fr,en}/*.png, et les aperçus avec la zone sûre dans le dossier donné en argument)
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const root = __dirname, previews = process.argv[2];
const b64 = f => 'data:image/png;base64,' + fs.readFileSync(f).toString('base64');

// safe : zone sûre d'Apple [x, y, largeur, hauteur]. phone : largeur de l'écran central. top : haut du téléphone central.
const sizes = {
  'universelle-5244x2950': { w: 5244, h: 2950, safe: [1921, 660, 1402, 962], phone: 1000, top: 330 },
  'en-tete-3840x1646': { w: 3840, h: 1646, safe: [1097, 493, 1646, 661], phone: 740, top: 215 },
};
// Du fond vers l'avant : écran, décalage horizontal (en largeurs de téléphone), échelle.
const phones = [['06-face-a-face', -2.0, .76], ['05-h2h-liste', 2.0, .76], ['04-matchs', -1.06, .88], ['08-tournois', 1.06, .88], ['02-classement', 0, 1]];

function page({ w, h, phone, top }, lang) {
  const line = (d, o) => `<path d="${d}" fill="none" stroke="#fff" stroke-width="${w * .003}" stroke-opacity="${o}"/>`;
  const devs = phones.map(([shot, dx, k]) => {
    const dw = phone * k, bez = dw * .025, full = dw + bez * 2, tall = phone * 2868 / 1320;
    return `<div class="dev" style="width:${full}px;padding:${bez}px;border-radius:${dw * .142}px;left:${w / 2 + dx * phone * .98 - full / 2}px;top:${top + tall * (1 - k) * .55}px"><img style="border-radius:${dw * .117}px" src="${b64(path.join(root, 'brutes/iphone', lang, shot + '.png'))}"></div>`;
  }).join('');
  return `<style>*{margin:0;box-sizing:border-box}body{width:${w}px;height:${h}px;position:relative;overflow:hidden;background:#7A1427}
  svg{position:absolute;inset:0}.dev{position:absolute;background:#0b0b0c;box-shadow:0 0 0 ${w * .001}px #57575c,0 ${h * .02}px ${h * .06}px rgba(0,0,0,.5)}.dev img{width:100%;display:block}</style>
  <svg width="${w}" height="${h}"><defs>
  <linearGradient id="g" x1="0" x2="1"><stop offset="0" stop-color="#7A1427"/><stop offset=".5" stop-color="#C02236"/><stop offset="1" stop-color="#7A1427"/></linearGradient>
  <linearGradient id="d" x1="0" y1="0" x2="0" y2="1"><stop offset=".35" stop-color="#121212" stop-opacity="0"/><stop offset="1" stop-color="#121212" stop-opacity=".65"/></linearGradient></defs>
  <rect width="${w}" height="${h}" fill="url(#g)"/>
  <g transform="translate(0 ${h * .3}) skewY(-4)">${line(`M0 0H${w} M0 ${h * .11}H${w} M0 ${h * .66}H${w}`, .13)}${line([.14, .5, .86].map(k => `M${w * k} 0L${w * (k - .07)} ${h}`).join(' '), .13)}</g>
  <rect width="${w}" height="${h}" fill="url(#d)"/></svg>${devs}`;
}

(async () => {
  const browser = await chromium.launch();
  for (const lang of ['fr', 'en']) for (const [name, s] of Object.entries(sizes)) {
    const out = path.join(root, 'entete', lang); fs.mkdirSync(out, { recursive: true });
    const p = await browser.newPage({ viewport: { width: s.w, height: s.h } });
    await p.setContent(page(s, lang)); await p.waitForTimeout(300);
    await p.screenshot({ path: path.join(out, `${name}.png`) });
    if (previews) {
      const [x, y, sw, sh] = s.safe;
      await p.evaluate(b => document.body.insertAdjacentHTML('beforeend', b), `<div style="position:absolute;left:${x}px;top:${y}px;width:${sw}px;height:${sh}px;outline:12px dashed #0ff"></div>`);
      await p.evaluate(k => document.documentElement.style.zoom = k, 1600 / s.w);
      await p.setViewportSize({ width: 1600, height: Math.round(s.h * 1600 / s.w) });
      await p.screenshot({ path: path.join(previews, `${lang}-${name}.png`) });
    }
    await p.close();
  }
  await browser.close();
})();
