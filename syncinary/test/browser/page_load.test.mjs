// Run against the release build of page_load_app.dart; see README.md here.
import assert from 'node:assert/strict';
import { mkdir, rm, writeFile } from 'node:fs/promises';
import { platform, arch, cpus } from 'node:os';
import { resolve } from 'node:path';
import test from 'node:test';
import { launchBrowser, waitFor } from './browser_support.mjs';

const budgetMs = 2000; // NFR-101: at most two seconds between pages.
const repetitions = 3;
const reportDirectory = resolve('build/page-load-report');
const markers = {
  login: ['Sign In'],
  signup: ['Sign up to continue', 'Sign Up'],
  verify: ['Verify your email', 'Check verification'],
  onboarding: ['Bring everyone along'],
  groups: ['My Groups', 'Trip 0'],
  join: ['Join Group', 'Host 0 — Invited trip 0'],
  detail: ['Trip Overview', 'Trip 0', 'Group User Status: Admin'],
  preferences: ['Set Preferences', 'Your travel preferences', 'Travel budget'],
  expenses: ['Cost Splitter', 'Expense 0: $25.00'],
  schedule: ['Schedule Builder', 'Activity 0'],
  'group-preferences': ['Group Preferences', 'Plan around what your group enjoys.'],
  map: ['Trip Map', 'Trip 0'],
  'flight-form': ['Find a flight'],
  flights: ['Flight Results', 'Benchmark Air 0'],
  'hotel-form': ['Find a place to stay'],
  hotels: ['Hotel Results', 'Benchmark Hotel 0'],
};

// A representative sequence through all 16 primary page variants, including
// revisits. This harness drives MaterialPageRoute directly; it does not exercise
// the buttons, authentication, writes, or search requests between these pages.
const journey = [
  'login', 'signup', 'verify', 'onboarding', 'groups', 'join', 'groups',
  'detail', 'preferences', 'detail', 'expenses', 'detail', 'schedule',
  'group-preferences', 'schedule', 'map', 'schedule', 'flight-form',
  'flights', 'flight-form', 'hotel-form', 'hotels', 'hotel-form',
  'schedule', 'detail', 'groups', 'login',
];

// Execute both timestamps in the browser. CDP/Node round-trip latency is not
// included. Two consecutive frames after route and content readiness allow a
// paint. Persistent child animations do not block navigation readiness.
async function measure(page, destination, navigate = true) {
  return page.evaluate(`new Promise((resolve, reject) => {
    const expected = ${JSON.stringify(markers[destination] ?? markers.groups)};
    if (${JSON.stringify(destination)} === 'map') {
      const counts = JSON.parse(window.pageLoadMetadata).counts;
      const stops = counts.days * counts.itemsPerDay;
      expected.push(stops + ' of ' + stops + ' stops on map');
    }
    const started = performance.now();
    if (${navigate}) window.pageLoadNavigate(${JSON.stringify(destination)});
    let readyFrames = 0;
    function frame() {
      if (window.pageLoadError) return reject(new Error(window.pageLoadError));
      const nodes = [...document.querySelectorAll('[id^="flt-semantic-node-"]')];
      const visible = (node) => {
        const r = node.getBoundingClientRect();
        return r.width > 0 && r.height > 0 && r.bottom > 0 && r.right > 0 &&
          r.top < innerHeight && r.left < innerWidth &&
          !node.closest('[aria-hidden="true"]');
      };
      const labels = [...new Set(nodes.filter(visible).flatMap(node =>
        [node.getAttribute('aria-label') ?? '', node.textContent.trim()]))].filter(Boolean);
      // Flutter may merge a card's title and subtitle into one semantic label.
      const hasLabel = label => labels.some(value => value === label ||
        value.startsWith(label + String.fromCharCode(10)) ||
        value.startsWith(label + String.fromCharCode(92) + 'n'));
      const ready = window.pageLoadReady === ${JSON.stringify(destination)} &&
        expected.every(hasLabel) &&
        !nodes.some(node => node.getAttribute('role') === 'progressbar' &&
          !node.hasAttribute('aria-valuenow') && visible(node));
      readyFrames = ready ? readyFrames + 1 : 0;
      if (readyFrames >= 2) return resolve(performance.now() - started);
      if (performance.now() - started > 8000) return reject(new Error(JSON.stringify({
        destination: ${JSON.stringify(destination)}, expected,
        labels: labels.filter(label => label.length < 500),
        routeReady: window.pageLoadReady,
        progress: nodes.filter(node => node.getAttribute('role') === 'progressbar')
          .map(node => node.outerHTML)
      })));
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  })`, true);
}

function checkBudget(sample) {
  assert.ok(Number.isFinite(sample.elapsedMs) && sample.elapsedMs > 0,
    `Missing timing: ${sample.from} -> ${sample.to}`);
  assert.ok(sample.elapsedMs <= budgetMs,
    `${sample.dataset}: ${sample.from} -> ${sample.to} took ${sample.elapsedMs.toFixed(1)}ms (limit ${budgetMs}ms)`);
}

function isFallbackFontError(error, blockedFontRequests) {
  // Match the engine's diagnostic and the exact request we deliberately blocked.
  // Minified function names change on rebuild and cannot identify an error.
  const match = /^(?:Error: )?Flutter Web engine failed to complete HTTP request to fetch "([^"]+)":/.exec(error.message ?? '');
  return error.text === 'Uncaught' &&
    error.url?.endsWith('/main.dart.js') &&
    error.exception?.className === 'Error' &&
    match !== null && blockedFontRequests.has(match[1]);
}

test('[N-101-1] only errors for deliberately blocked fallback fonts are excluded', () => {
  const url = 'https://fonts.gstatic.com/s/notocoloremoji/test.woff2';
  const blocked = new Set([url]);
  const error = {
    text: 'Uncaught', url: 'http://localhost/main.dart.js',
    exception: { className: 'Error' },
    message: `Flutter Web engine failed to complete HTTP request to fetch "${url}": TypeError: Failed to fetch`,
  };
  assert.equal(isFallbackFontError(error, blocked), true);
  assert.equal(isFallbackFontError(error, new Set()), false);
  assert.equal(isFallbackFontError({ ...error, message: 'Unrelated application error' }, blocked), false);
  assert.equal(isFallbackFontError({ ...error, message: undefined }, blocked), false);
});

function summary(samples) {
  const grouped = new Map();
  for (const sample of samples) {
    const key = `${sample.dataset}|${sample.from}|${sample.to}`;
    const values = grouped.get(key) ?? [];
    values.push(sample.elapsedMs);
    grouped.set(key, values);
  }
  return [...grouped].map(([key, values]) => {
    values.sort((a, b) => a - b);
    const [dataset, from, to] = key.split('|');
    return { dataset, from, to, samples: values.length,
      medianMs: values[Math.floor(values.length / 2)], maxMs: values.at(-1) };
  });
}

test('[N-101-1] primary page transitions stay within two seconds in release Chrome',
  { timeout: 240_000 }, async (t) => {
    await mkdir(reportDirectory, { recursive: true });
    await rm(resolve(reportDirectory, 'failure.png'), { force: true });
    const report = {
      testId: 'N-101-1', requirement: 'NFR-101', budgetMs, repetitions,
      startedAt: new Date().toISOString(), complete: false,
      scope: 'Release Flutter page rendering, synthetic MaterialPageRoute transitions, in-memory data, offline map tiles; excludes live services, search latency, cold startup, emoji/symbol fallback font downloads, dialogs and mobile devices.',
      environment: { platform: platform(), arch: arch(), cpu: cpus()[0]?.model,
        node: process.version, commit: process.env.GITHUB_SHA ?? null },
      datasets: {}, samples: [],
    };
    let page;
    try {
      const browser = await launchBrowser(t, 'build/page-load');
      page = browser.page;
      report.environment.chrome = await page.send('Browser.getVersion');
      await page.send('Emulation.setDeviceMetricsOverride', {
        width: 1280, height: 900, deviceScaleFactor: 1, mobile: false,
      });
      report.environment.viewport = { width: 1280, height: 900, deviceScaleFactor: 1 };
      await page.send('Network.enable');
      // The fixture's only resources should be served by its local HTTP server.
      await page.send('Fetch.enable', { patterns: [{ urlPattern: '*' }] });
      const externalRequests = [];
      const blockedFontRequests = new Set();
      page.onRequest = async ({ requestId, request }) => {
        const url = new URL(request.url);
        const external = ['http:', 'https:'].includes(url.protocol) && url.origin !== browser.origin;
        // CanvasKit requests these optional fallback glyphs even when engine
        // resources are bundled locally. Keep them offline and disclose their
        // exclusion; every other external HTTP request is an unexpected failure.
        const fallbackFont = url.origin === 'https://fonts.gstatic.com' &&
          /^\/s\/(notocoloremoji|notosanssymbols2)\/.*\.woff2$/.test(url.pathname);
        if (external && fallbackFont) blockedFontRequests.add(request.url);
        else if (external) externalRequests.push(request.url);
        await page.send(external ? 'Fetch.failRequest' : 'Fetch.continueRequest',
          external ? { requestId, errorReason: 'BlockedByClient' } : { requestId });
      };
      for (const dataset of ['normal', 'large']) {
        await page.send('Page.navigate', { url: `${browser.origin}/?dataset=${dataset}` });
        await waitFor(() => page.evaluate(`location.search === ${JSON.stringify(`?dataset=${dataset}`)} &&
          typeof window.pageLoadNavigate === 'function'`), 'benchmark startup');
        const metadata = JSON.parse(await page.evaluate('window.pageLoadMetadata'));
        assert.equal(metadata.release, true, 'Performance must be measured in a release build');
        assert.deepEqual(metadata.pages.slice().sort(), Object.keys(markers).sort(), 'Every fixture page needs a readiness assertion');
        assert.deepEqual([...new Set(journey)].sort(), metadata.pages.slice().sort(), 'Every primary page must be visited');
        report.datasets[dataset] = metadata.counts;
        // Exclude only initial app download/startup, not the first transition.
        await measure(page, 'login', false);
        for (let repetition = 1; repetition <= repetitions; repetition++) {
          for (let i = 1; i < journey.length; i++) {
            const [from, to] = [journey[i - 1], journey[i]];
            const elapsedMs = await measure(page, to);
            report.samples.push({ dataset, repetition, from, to, elapsedMs });
          }
          t.diagnostic(`${dataset}, pass ${repetition}: measured ${journey.length - 1} transitions`);
        }
      }
      // This must fail the same budget assertion used for measured samples.
      {
        const elapsedMs = await measure(page, 'slow-groups');
        const sample = { dataset: 'negative-control', from: 'login', to: 'slow-groups', elapsedMs };
        report.negativeControl = sample;
        assert.ok(elapsedMs >= 2300, 'Measurement must wait for content, not just the page title');
        assert.throws(() => checkBudget(sample), /limit 2000ms/);
        t.diagnostic(`Negative control rejected: ${elapsedMs.toFixed(1)}ms`);
      }
      assert.deepEqual(externalRequests, [], 'Benchmark attempted external network requests');
      report.blockedFallbackFonts = [...blockedFontRequests];
      await Promise.all(page.errorMessages);
      const unexpectedErrors = page.errors.filter(error =>
        !isFallbackFontError(error, blockedFontRequests));
      assert.deepEqual(unexpectedErrors, [], 'Unexpected browser/runtime errors');
      assert.equal(report.samples.length, 2 * repetitions * (journey.length - 1));
      report.complete = true;
      const violations = report.samples.filter(sample => sample.elapsedMs > budgetMs);
      report.violations = violations;
      assert.equal(violations.length, 0, violations.map(sample =>
        `${sample.dataset}: ${sample.from} -> ${sample.to}: ${sample.elapsedMs.toFixed(1)}ms`).join('\n'));
      for (const sample of report.samples) checkBudget(sample);
      report.passed = true;
    } catch (error) {
      report.passed = false;
      report.error = error.stack;
      if (page) {
        report.browserErrors = page.errors;
        const shot = await page.send('Page.captureScreenshot').catch(() => null);
        if (shot) await writeFile(resolve(reportDirectory, 'failure.png'), Buffer.from(shot.data, 'base64'));
      }
      throw error;
    } finally {
      report.finishedAt = new Date().toISOString();
      report.summary = summary(report.samples);
      await writeFile(resolve(reportDirectory, 'timings.json'), JSON.stringify(report, null, 2) + '\n');
      const markdown = [
        '# N-101-1 page-transition timings', '',
        `Result: ${report.passed ? 'PASS' : 'FAIL'}; complete: ${report.complete}; limit: ${budgetMs} ms per sample.`, '',
        report.scope, '',
        '| Dataset | From | To | Samples | Median (ms) | Max (ms) |',
        '| --- | --- | --- | ---: | ---: | ---: |',
        ...report.summary.map(row => `| ${row.dataset} | ${row.from} | ${row.to} | ${row.samples} | ${row.medianMs.toFixed(1)} | ${row.maxMs.toFixed(1)} |`),
        '', report.error ? `Failure:\n\n\`\`\`\n${report.error}\n\`\`\`` : '',
      ].join('\n');
      await writeFile(resolve(reportDirectory, 'timings.md'), markdown + '\n');
    }
  });
