// The home page's "Get Started" in a real browser, in a real Pi Web build: the Omnigent note that the combined adapter
// adds (#get-started-omnigent) sits on a line of its own under the three project cards, centred on them, at a wide
// desktop (1366), a narrow desktop (1000) and a phone (390). Up to native 0.2.27 the note was a second item of the
// centred flex row .project-onboarding-page and stood beside the cards, against the third one (rootfs/pi-web/
// native-ai-accounts.patch, app/settings.css, now lets that row wrap). Same harness and needs as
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
  test(`${label}: the Omnigent note is under the project cards and centred on them`, async t => {
    const f = await piweb(t);
    const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE, headless: true, args: ['--no-sandbox', '--disable-dev-shm-usage'] });
    t.after(() => browser.close());
    const context = await browser.newContext({ viewport, locale, isMobile: phone, hasTouch: phone });
    const page = await context.newPage();
    const failures = [];
    page.on('pageerror', error => failures.push(String(error)));
    await page.goto(`http://127.0.0.1:${f.port}/`, { waitUntil: 'domcontentloaded' });
    const note = page.locator('.project-onboarding-page > #get-started-omnigent');
    const grid = page.locator('.project-onboarding-page ul.project-onboarding-grid');
    await grid.waitFor({ state: 'visible', timeout: 30_000 });
    await note.waitFor({ state: 'visible', timeout: 30_000 });
    // Let fonts and the sidebar settle before measuring.
    await page.waitForTimeout(800);
    const m = await page.evaluate(() => {
      const box = el => { const r = el.getBoundingClientRect(); return { left: r.left, right: r.right, top: r.top, bottom: r.bottom, width: r.width }; };
      const pageEl = document.querySelector('.project-onboarding-page');
      const noteEl = pageEl.querySelector(':scope > #get-started-omnigent');
      const gridEl = pageEl.querySelector('ul.project-onboarding-grid');
      const cards = [...gridEl.querySelectorAll('li.project-onboarding-cell')].map(box);
      // The text's own extent (the <p> is a full-width block): a Range over its contents.
      const range = document.createRange(); range.selectNodeContents(noteEl);
      const lines = [...range.getClientRects()];
      const text = { left: Math.min(...lines.map(r => r.left)), right: Math.max(...lines.map(r => r.right)) };
      return { page: box(pageEl), note: box(noteEl), grid: box(gridEl), cards, text, textAlign: getComputedStyle(noteEl).textAlign, inner: noteEl.innerText };
    });
    const centre = b => (b.left + b.right) / 2;
    const detail = JSON.stringify(m);
    assert.equal(m.cards.length, 3, detail);
    assert.ok(m.inner.trim().length > 10, `the note has its text (${detail})`);
    // Below every card, not beside the last one.
    const lowest = Math.max(...m.cards.map(c => c.bottom));
    assert.ok(m.note.top >= lowest - 0.5, `the note starts under the cards (${detail})`);
    // Its box spans the cards' column, and the text is centred on that column.
    assert.ok(Math.abs(centre(m.note) - centre(m.grid)) <= 2, `the note's box is centred on the cards (${detail})`);
    assert.ok(Math.abs(centre(m.text) - centre(m.grid)) <= 3, `the note's text is centred on the cards (${detail})`);
    assert.equal(m.textAlign, 'center');
    assert.ok(m.text.left >= m.grid.left - 0.5 && m.text.right <= m.grid.right + 0.5, `the text stays inside the cards' column (${detail})`);
    // The cards keep the column they have without the note: wide enough for three across on a desktop.
    if (!phone && viewport.width >= 1200) {
      assert.ok(m.grid.width >= 760, `the cards keep their 820px column (${detail})`);
      const tops = m.cards.map(c => Math.round(c.top));
      assert.equal(new Set(tops).size, 1, `three cards across (${detail})`);
    }
    // Nothing runs off the screen.
    assert.ok(m.note.right <= viewport.width + 0.5 && m.text.left >= 0, `the note fits the screen (${detail})`);
    if (evidence) {
      await page.screenshot({ path: path.join(evidence, `home-get-started-${label}.png`) });
      fs.writeFileSync(path.join(evidence, `home-get-started-${label}.json`), JSON.stringify(m, null, 2) + '\n');
    }
    assert.deepEqual(failures, []);
  });
}
