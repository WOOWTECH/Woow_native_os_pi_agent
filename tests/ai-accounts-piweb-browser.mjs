// Settings › AI 帳號 in a real browser, in a real Pi Web build (desktop and phone widths). Stand-in CLIs only; nothing
// leaves the machine. Needs a Playwright package and a Chromium:
//   PIWEB_TREE=<built pi-web> PLAYWRIGHT_MODULE=/abs/playwright-core/index.mjs CHROMIUM_EXECUTABLE=/abs/chrome \
//     [EVIDENCE_DIR=/abs/dir] node --test tests/ai-accounts-piweb-browser.mjs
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

for (const [label, viewport] of [['desktop', { width: 1365, height: 900 }], ['phone', { width: 390, height: 844 }]]) {
  test(`${label}: the AI 帳號 tab after Agent Connect frames the page, which signs in to Codex`, async t => {
    const f = await piweb(t);
    const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE, headless: true, args: ['--no-sandbox', '--disable-dev-shm-usage'] });
    t.after(() => browser.close());
    const context = await browser.newContext({ viewport, locale: 'en-US', isMobile: label === 'phone', hasTouch: label === 'phone' });
    const page = await context.newPage();
    const failures = [];
    page.on('pageerror', error => failures.push(String(error)));
    await page.goto(`http://127.0.0.1:${f.port}/`, { waitUntil: 'domcontentloaded' });
    // On a phone the sidebar, which holds the Settings button, is folded away first.
    const settings = page.getByRole('button', { name: /^(Settings|設定|设置)$/ }).first();
    const inView = async () => { const box = await settings.boundingBox(); return Boolean(box && box.x >= 0 && box.x + box.width <= viewport.width); };
    // Until the page has hydrated a click on the toggle does nothing, so look again until the sidebar is in view.
    for (let attempt = 0; attempt < 20 && !(await inView()); attempt++) {
      const show = page.getByRole('button', { name: /^(Show sidebar|顯示側邊欄|显示侧边栏)$/ }).first();
      if (await show.count()) await show.click();
      await page.waitForTimeout(500);
    }
    await settings.click();
    const dialog = page.getByRole('dialog');
    await dialog.waitFor();
    if (label === 'desktop') {
      const tabs = dialog.locator('nav.settings-section-tabs button');
      const names = (await tabs.allInnerTexts()).map(text => text.trim());
      assert.equal(names.indexOf('AI 帳號'), names.indexOf('Agent Connect') + 1, names.join(' | '));
      assert.equal(names.at(-1), 'AI 帳號');
      await tabs.filter({ hasText: 'AI 帳號' }).click();
    } else {
      // Pi Web 0.25.0 shows one Settings level at a time on a phone (upstream 9afc5084; up to 0.10.0 a <select>): the
      // Settings button opens a list of the sections, in the order of the desktop tabs, and a row opens its section.
      const home = dialog.locator('nav.settings-phone-home');
      if (!(await home.count())) {
        const back = dialog.locator('button.settings-phone-back');
        if (await back.count()) await back.click();
      }
      const rows = home.locator('button.settings-phone-home-item');
      await rows.first().waitFor();
      const names = (await rows.allInnerTexts()).map(text => text.trim());
      assert.equal(names.indexOf('AI 帳號'), names.indexOf('Agent Connect') + 1, names.join(' | '));
      assert.equal(names.at(-1), 'AI 帳號');
      await rows.filter({ hasText: 'AI 帳號' }).click();
    }
    const frameElement = dialog.locator('iframe[title="AI 帳號"]');
    await frameElement.waitFor();
    assert.equal(await frameElement.getAttribute('src'), '/ai-accounts?embedded=1');
    const box = await frameElement.boundingBox();
    assert.ok(box && box.width > viewport.width * 0.6 && box.height > 300, `the frame fills the section (${JSON.stringify(box)})`);
    const frame = page.frameLocator('iframe[title="AI 帳號"]');
    const card = name => frame.locator('section.provider').filter({ has: frame.getByRole('heading', { name, exact: true }) });
    await card('Claude Code').waitFor(); await card('Codex').waitFor();
    if (evidence) await page.screenshot({ path: path.join(evidence, `ai-accounts-${label}.png`) });
    await card('Codex').getByRole('button', { name: '登入' }).click();
    await frame.locator('#device-code').filter({ hasText: 'ABCD-12345' }).waitFor();
    fs.writeFileSync(path.join(f.control, 'approve-Y'), '');
    await card('Codex').getByText('y@example.test').first().waitFor({ timeout: 20_000 });
    if (evidence) await page.screenshot({ path: path.join(evidence, `ai-accounts-${label}-signed-in.png`) });
    // Escape inside the page closes Settings, as it does in the other sections.
    await frame.locator('#refresh').press('Escape');
    await dialog.waitFor({ state: 'detached', timeout: 5000 });
    assert.deepEqual(failures, []);
  });
}
