// The home page's "Get Started" in a real browser, in a real Pi Web build (pinned Pi Web 0.25.0 + the Omnigent plugin's
// combined adapter + rootfs/pi-web/native-ai-accounts.patch): the three project cards and nothing about Omnigent. The
// owner asked (12-27) that the Omnigent hint (#get-started-omnigent, "Open Settings at the bottom, then choose Omnigent…")
// be removed and the three-card style kept; Omnigent 0.3.52-antigravity.0 no longer adds it. Checked at a wide desktop
// (1366, zh-TW and en-US), a narrow desktop (1000) and a phone (390). Same harness and needs as
// tests/ai-accounts-piweb-browser.mjs:
//   PIWEB_TREE=<built pi-web> PLAYWRIGHT_MODULE=/abs/playwright-core/index.mjs CHROMIUM_EXECUTABLE=/abs/chrome \
//     [EVIDENCE_DIR=/abs/dir] node --test tests/home-get-started-browser.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { piweb } from './ai-accounts-piweb-harness.mjs';

assert.ok(process.env.PLAYWRIGHT_MODULE && process.env.CHROMIUM_EXECUTABLE, 'PLAYWRIGHT_MODULE and CHROMIUM_EXECUTABLE are required');
const { chromium } = await import(pathToFileURL(process.env.PLAYWRIGHT_MODULE).href);
const evidence = process.env.EVIDENCE_DIR;
if (evidence) fs.mkdirSync(evidence, { recursive: true });

const cases = [
  ['desktop-1366-zh', { width: 1366, height: 900 }, 'zh-TW', false],
  ['desktop-1366-en', { width: 1366, height: 900 }, 'en-US', false],
  ['desktop-1000-en', { width: 1000, height: 800 }, 'en-US', false],
  ['phone-390-zh', { width: 390, height: 844 }, 'zh-TW', true],
];

for (const [label, viewport, locale, phone] of cases) {
  test(`${label}: Get Started shows the three cards and no Omnigent hint`, async t => {
    const f = await piweb(t);
    const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE, headless: true, args: ['--no-sandbox', '--disable-dev-shm-usage'] });
    t.after(() => browser.close());
    const context = await browser.newContext({ viewport, locale, isMobile: phone, hasTouch: phone });
    const page = await context.newPage();
    const failures = [];
    page.on('pageerror', error => failures.push(String(error)));
    await page.goto(`http://127.0.0.1:${f.port}/`, { waitUntil: 'domcontentloaded' });
    const grid = page.locator('.project-onboarding-page ul.project-onboarding-grid');
    await grid.waitFor({ state: 'visible', timeout: 30_000 });
    // Let fonts and the sidebar settle before measuring.
    await page.waitForTimeout(800);
    const m = await page.evaluate(() => {
      const box = el => { const r = el.getBoundingClientRect(); return { left: r.left, right: r.right, top: r.top, bottom: r.bottom, width: r.width }; };
      const pageEl = document.querySelector('.project-onboarding-page');
      const gridEl = pageEl.querySelector('ul.project-onboarding-grid');
      // Pi Web's own padding is 16px left and 52px right (the composer's column), so "centred" is on the content box.
      const cs = getComputedStyle(pageEl), pb = pageEl.getBoundingClientRect();
      const content = { left: pb.left + pageEl.clientLeft + parseFloat(cs.paddingLeft), right: pb.left + pageEl.clientLeft + pageEl.clientWidth - parseFloat(cs.paddingRight) };
      return {
        page: box(pageEl), content, grid: box(gridEl),
        cards: [...gridEl.querySelectorAll('li.project-onboarding-cell')].map(box),
        hintElements: document.querySelectorAll('#get-started-omnigent, .get-started-note').length,
        children: [...pageEl.children].map(el => el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + (el.className ? '.' + String(el.className).split(/\s+/).join('.') : '')),
        text: pageEl.innerText.replace(/\s+/g, ' '),
      };
    });
    const detail = JSON.stringify(m);
    assert.equal(m.cards.length, 3, detail);
    assert.equal(m.hintElements, 0, `no Omnigent hint element on the page (${detail})`);
    assert.doesNotMatch(m.text, /Omnigent/, `the Get Started page does not mention Omnigent (${detail})`);
    assert.equal(m.children.length, 1, `Get Started is the only thing on the onboarding page (${detail})`);
    // The cards are centred in the page's content box (as upstream Pi Web 0.25.0 lays them out) and keep the three-card style.
    const centre = b => (b.left + b.right) / 2;
    assert.ok(Math.abs(centre(m.grid) - centre(m.content)) <= 2, `the cards are centred (${detail})`);
    if (!phone && viewport.width >= 1200) {
      assert.ok(m.grid.width >= 760, `the cards keep their 820px column (${detail})`);
      assert.equal(new Set(m.cards.map(c => Math.round(c.top))).size, 1, `three cards across (${detail})`);
    }
    assert.ok(m.grid.right <= viewport.width + 0.5 && m.grid.left >= -0.5, `the cards fit the screen (${detail})`);
    if (evidence) {
      await page.screenshot({ path: path.join(evidence, `home-get-started-${label}.png`) });
      fs.writeFileSync(path.join(evidence, `home-get-started-${label}.json`), JSON.stringify(m, null, 2) + '\n');
    }
    assert.deepEqual(failures, []);
  });
}
