'use strict';

// Cloud Build only receives the files allowlisted in .gcloudignore (and the
// Docker build context only the ones in .dockerignore). Tests run on the full
// checkout, so a module missing from either list only fails at deploy time,
// when the container can't start. v0.7.0 failed to deploy that way.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = __dirname;

function allowlisted(ignoreFile) {
  return new Set(
    fs.readFileSync(path.join(ROOT, ignoreFile), 'utf8')
      .split(/\r?\n/)
      .filter((line) => line.startsWith('!'))
      .map((line) => line.slice(1).trim()),
  );
}

// Every local file server.js loads, directly or through other local modules.
function localModules(entry) {
  const seen = new Set();
  const queue = [entry];
  while (queue.length) {
    const file = queue.shift();
    if (seen.has(file)) continue;
    seen.add(file);
    const src = fs.readFileSync(path.join(ROOT, file), 'utf8');
    for (const [, spec] of src.matchAll(/require\(\s*['"](\.\/[^'"]+)['"]\s*\)/g)) {
      let rel = path.posix.normalize(spec);
      if (!path.extname(rel)) rel += '.js';
      queue.push(rel);
    }
  }
  return [...seen].sort();
}

const modules = localModules('server.js');

test('server.js local module graph is found', () => {
  assert.ok(modules.includes('server.js'));
  assert.ok(modules.includes('recommendationRoute.js'));
});

for (const ignoreFile of ['.gcloudignore', '.dockerignore']) {
  test(`${ignoreFile} allowlists every module server.js loads`, () => {
    const allowed = allowlisted(ignoreFile);
    const missing = modules.filter((m) => !allowed.has(m));
    assert.deepEqual(missing, [], `add these to proxy/${ignoreFile}: ${missing.join(', ')}`);
  });
}
