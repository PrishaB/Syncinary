// From syncinary/ (Node 22+ and Chrome required):
// flutter build web --debug --no-web-resources-cdn --target=test/browser/onboarding_refresh_app.dart --output=build/onboarding-refresh
// node --test test/browser/onboarding_refresh.test.mjs
// Uses Chrome's DevTools protocol so a reload replaces the actual document,
// Dart runtime and navigator, rather than rebuilding widgets in one runtime.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { existsSync } from 'node:fs';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, isAbsolute, join, relative, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import test from 'node:test';

const build = resolve('build/onboarding-refresh');
const chromePath = process.env.CHROME_EXECUTABLE ?? [
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
].find(existsSync);

async function waitFor(check, description) {
  const deadline = Date.now() + 25_000;
  while (Date.now() < deadline) {
    const result = await check();
    if (result) return result;
    await delay(100);
  }
  throw new Error(`Timed out: ${description}`);
}

class DevTools {
  constructor(socket) {
    this.socket = socket;
    this.nextId = 0;
    this.pending = new Map();
    this.errors = [];
    socket.addEventListener('message', ({ data }) => {
      const message = JSON.parse(data);
      if (message.method === 'Runtime.exceptionThrown') {
        this.errors.push(message.params.exceptionDetails);
      }
      const callback = this.pending.get(message.id);
      if (!callback) return;
      this.pending.delete(message.id);
      clearTimeout(callback.timer);
      if (message.error) callback.reject(new Error(JSON.stringify(message.error)));
      else callback.resolve(message.result);
    });
  }

  send(method, params = {}) {
    const id = ++this.nextId;
    return new Promise((resolveMessage, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`Chrome did not respond to ${method}`));
      }, 10_000);
      this.pending.set(id, { resolve: resolveMessage, reject, timer });
      this.socket.send(JSON.stringify({ id, method, params }));
    });
  }

  async evaluate(expression) {
    const result = await this.send('Runtime.evaluate', {
      expression, returnByValue: true,
    });
    if (result.exceptionDetails) throw new Error(JSON.stringify(result.exceptionDetails));
    return result.result.value;
  }
}

// Flutter exposes text and button labels through its semantics DOM.
function elementExpression(label) {
  return `[...document.querySelectorAll('[id^="flt-semantic-node-"]')].find(element =>
    element.getAttribute('aria-label') === ${JSON.stringify(label)} ||
    element.textContent.trim() === ${JSON.stringify(label)})`;
}

async function visible(page, label) {
  return page.evaluate(`Boolean(${elementExpression(label)})`);
}

async function expectPage(page, label) {
  try {
    await waitFor(() => visible(page, label), `showing ${label}`);
  } catch (error) {
    const state = await page.evaluate(`({
      url: location.href,
      body: document.body.innerHTML.slice(-6000)
    })`);
    throw new Error(`${error.message}\n${JSON.stringify({ state, errors: page.errors })}`);
  }
}

async function click(page, label) {
  const point = await waitFor(() => page.evaluate(`(() => {
    const element = ${elementExpression(label)};
    if (!element || element.getAttribute('aria-disabled') === 'true') return null;
    const rect = element.getBoundingClientRect();
    return rect.width && rect.height
      ? {x: rect.x + rect.width / 2, y: rect.y + rect.height / 2} : null;
  })()`), `clickable ${label}`);
  await page.send('Input.dispatchMouseEvent', {
    type: 'mousePressed', ...point, button: 'left', clickCount: 1,
  });
  await page.send('Input.dispatchMouseEvent', {
    type: 'mouseReleased', ...point, button: 'left', clickCount: 1,
  });
}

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
    assert.ok(chromePath, 'Install Chrome or set CHROME_EXECUTABLE');
    assert.ok(existsSync(join(build, 'index.html')), 'Build onboarding_refresh_app.dart first');
    const mime = {
      '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
      '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf',
    };
    const server = createServer(async (request, response) => {
      try {
        const pathname = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
        const file = resolve(build, `.${pathname === '/' ? '/index.html' : pathname}`);
        const inside = relative(build, file);
        if (inside.startsWith('..') || isAbsolute(inside)) {
          response.writeHead(403).end();
          return;
        }
        const data = await readFile(file);
        response.writeHead(200, {
          'Content-Type': mime[extname(file)] ?? 'application/octet-stream',
          'Cache-Control': 'no-store',
        }).end(data);
      } catch {
        response.writeHead(404).end();
      }
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    t.after(() => {
      server.closeAllConnections();
      server.close();
    });
    const origin = `http://127.0.0.1:${server.address().port}`;
    const profilePrefix = join(tmpdir(), 'syncinary-onboarding-');
    const profile = await mkdtemp(profilePrefix);
    const browser = spawn(chromePath, [
      '--headless=new', '--no-sandbox', '--disable-dev-shm-usage',
      '--enable-unsafe-swiftshader', '--window-size=1280,900',
      '--remote-debugging-port=0', `--user-data-dir=${profile}`, 'about:blank',
    ], { windowsHide: true, stdio: ['ignore', 'ignore', 'pipe'] });
    let browserLog = '';
    let browserError;
    browser.on('error', (error) => { browserError = error; });
    browser.stderr.on('data', (data) => { browserLog += data; });
    t.after(async () => {
      if (browser.pid && browser.exitCode === null) {
        const exited = once(browser, 'exit');
        browser.kill();
        await exited;
      }
      // Delete only this test's unique temporary Chrome profile.
      assert.ok(resolve(profile).startsWith(resolve(profilePrefix)));
      await rm(profile, { recursive: true, force: true, maxRetries: 5 });
    });
    const browserEndpoint = await waitFor(() => {
      if (browserError) throw browserError;
      if (browser.exitCode !== null) throw new Error(browserLog);
      return browserLog.match(/DevTools listening on (ws:\/\/\S+)/)?.[1];
    }, 'Chrome startup');
    const endpoint = new URL(browserEndpoint);
    const target = await fetch(`http://${endpoint.host}/json/new?about:blank`, {
      method: 'PUT',
    }).then((response) => response.json());
    const socket = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolveOpen, reject) => {
      socket.addEventListener('open', resolveOpen, { once: true });
      socket.addEventListener('error', reject, { once: true });
    });
    t.after(() => socket.close());
    const page = new DevTools(socket);
    await page.send('Page.enable');
    await page.send('Runtime.enable');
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
