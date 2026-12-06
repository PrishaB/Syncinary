// From syncinary/ (Node 22+ and Chrome required):
// flutter build web --debug --no-web-resources-cdn --target=test/browser/onboarding_refresh_app.dart --output=build/onboarding-refresh
// node --test test/browser/onboarding_refresh.test.mjs
// Uses Chrome's DevTools protocol so a reload replaces the actual document,
// Dart runtime and navigator, rather than rebuilding widgets in one runtime.
import assert from 'node:assert/strict';
import test from 'node:test';
import { click, expectPage, launchBrowser, visible, waitFor } from './browser_support.mjs';

async function reload(page) {
  // This property cannot survive navigation; verify a real new JS document.
  await page.evaluate('window.beforeOnboardingReload = true');
  await page.send('Page.reload', { ignoreCache: true });
  await waitFor(
    () => page.evaluate('window.beforeOnboardingReload === undefined'),
    'a new document after Page.reload',
  );
}

test('[302-1] tutorial survives browser reload and completion returns to groups',
  { timeout: 120_000 }, async (t) => {
    const { page, origin } = await launchBrowser(t, 'build/onboarding-refresh');
    await page.send('Page.navigate', { url: origin });
    await expectPage(page, 'Verify your email');
    await click(page, 'Check verification');
    await expectPage(page, 'Bring everyone along');
    await waitFor(() => page.evaluate("location.hash === '#/onboarding'"), 'tutorial URL');

    // Reload on entry, in the middle, and on the final slide.
    for (let slide = 0; slide < 3; slide++) {
      for (let next = 0; next < slide; next++) {
        await click(page, 'Next slide');
        await expectPage(page, next === 0 ? 'Make a plan together' : 'Share the adventure');
      }
      await reload(page);
      await expectPage(page, 'Bring everyone along');
      assert.equal(await visible(page, 'My Groups'), false);
      assert.equal(await page.evaluate('location.hash'), '#/onboarding');
    }
    await click(page, 'Next slide');
    await expectPage(page, 'Make a plan together');
    await click(page, 'Next slide');
    await expectPage(page, 'Share the adventure');
    await click(page, 'Go to main screen');
    await expectPage(page, 'My Groups');
    await waitFor(() => page.evaluate("location.hash !== '#/onboarding'"), 'groups URL');
    await reload(page);
    await expectPage(page, 'My Groups');
    assert.equal(await visible(page, 'Bring everyone along'), false);

    for (const [session, expected] of [
      ['signed-out', 'Sign In'], ['unverified', 'Verify your email'],
    ]) {
      await t.test(`[302-1] direct tutorial URL blocks ${session} sessions`, async () => {
        await page.send('Page.navigate', { url: `${origin}/?session=${session}#/onboarding` });
        await expectPage(page, expected);
        assert.equal(await visible(page, 'Bring everyone along'), false);
        assert.equal(await visible(page, 'My Groups'), false);
      });
    }
  });
