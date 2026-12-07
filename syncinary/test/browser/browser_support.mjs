import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { existsSync } from 'node:fs';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, isAbsolute, join, relative, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const chromePath = process.env.CHROME_EXECUTABLE ?? [
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
].find(existsSync);

export async function waitFor(check, description) {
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
    this.errorMessages = [];
    socket.addEventListener('message', ({ data }) => {
      const message = JSON.parse(data);
      if (message.method === 'Fetch.requestPaused') {
        this.onRequest?.(message.params).catch(error => this.errors.push(String(error)));
      }
      if (message.method === 'Runtime.exceptionThrown') {
        const error = message.params.exceptionDetails;
        this.errors.push(error);
        // Dart release exceptions expose their useful message through a getter,
        // which CDP's preview does not evaluate. Read it before navigation
        // destroys the execution context; leave failed reads as unknown errors.
        if (error.exception?.objectId) {
          this.errorMessages.push(this.send('Runtime.callFunctionOn', {
            objectId: error.exception.objectId,
            functionDeclaration: 'function() { return String(this); }',
            returnByValue: true,
          }).then(result => { error.message = result.result?.value; }).catch(() => {}));
        }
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

  async evaluate(expression, awaitPromise = false) {
    const result = await this.send('Runtime.evaluate', {
      expression, returnByValue: true, awaitPromise,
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

export async function visible(page, label) {
  return page.evaluate(`Boolean(${elementExpression(label)})`);
}

export async function expectPage(page, label) {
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

export async function click(page, label) {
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

export async function launchBrowser(t, buildPath) {
  const build = resolve(buildPath);
  assert.ok(chromePath, 'Install Chrome or set CHROME_EXECUTABLE');
  assert.ok(existsSync(join(build, 'index.html')), `Build the browser fixture into ${build} first`);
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
  const profilePrefix = join(tmpdir(), 'syncinary-browser-');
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
  return { page, origin };
}
