'use strict';

// Run the exported shell's startup code with controlled HTTP, engine and DOM events.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const shell = fs.readFileSync(path.join(__dirname, '../web/shell.html'), 'utf8');
const launch = new Function('window', 'document', 'navigator', 'Engine', '$GODOT_CONFIG',
    '$GODOT_THREADS_ENABLED', 'console', shell.split('<script>')[1].split('</script>')[0]);
const tick = () => new Promise(resolve => setImmediate(resolve));
const entry = {encoding: 'identity', size: 3, compressedBytes: 3,
    parts: [{path: 'chunks/index.pck.00.abcdef123456.part', size: 3}]};
const manifest = {version: 3, files: {'index.pck': entry}};

async function boot({config = {requiredChunkFiles: ['index.pck']}, files = manifest,
    response, part = new Response('pck'), start} = {}) {
    const calls = [], elements = {}, timers = [];
    const document = {getElementById(id) {
        return elements[id] ??= {classList: new Set(), hasAttribute: () => true,
            removeAttribute() {}, addEventListener(name, cb) { this[name] = cb; }};
    }};
    const window = {
        MAIVALLEY_CONFIG: config, location: {href: 'https://site.test/game/', reload() { calls.push('reload'); }},
        addEventListener() {}, setTimeout(cb) { timers.push(cb); },
        async fetch(input) {
            const key = new URL(input, this.location.href).pathname.slice('/game/'.length);
            calls.push(key);
            if (key === 'chunks-manifest.json') return response || Response.json(files);
            return part;
        },
    };
    class Engine {
        static getMissingFeatures() { return []; }
        async startGame(options) {
            calls.push('start');
            if (start) return start(window, options);
            assert.equal(await (await window.fetch('index.pck')).text(), 'pck');
        }
    }
    launch(window, document, {}, Engine, {}, false, {warn() {}, error() {}});
    await tick();
    return {window, calls, elements, timers};
}

function failed(page, reason) {
    const {window, elements} = page;
    assert.equal(window._mvReady, false);
    assert.ok(elements['mv-retry-slot'].classList.has('is-visible'));
    assert.match(elements['mv-notice'].textContent, reason);
}

async function check() {
    for (const [params, reason] of [
        [{config: {}}, /配置/],
        [{response: new Response('', {status: 500})}, /清单.*HTTP 500/],
        [{response: new Response('broken-json')}, /清单.*JSON/],
        [{files: {version: 3, files: {}}}, /清单.*index.pck/],
        [{files: {version: 3, files: {'index.pck': {parts: []}}}}, /清单.*index.pck/],
        [{files: {version: 3, files: {'index.pck': {...entry, compressedBytes: 2}}}}, /清单.*index.pck/],
        [{files: {version: 99, files: manifest.files}}, /清单.*版本/],
    ]) {
        const page = await boot(params);
        assert.ok(!page.calls.includes('start'), page.calls.join(', '));
        assert.ok(!page.calls.includes('index.pck'));
        failed(page, reason);
    }
    const missing = await boot({part: new Response('', {status: 404})});
    failed(missing, /分片.*404/);
    assert.ok(!missing.calls.includes('index.pck'));
    const valid = await boot();
    assert.deepEqual(valid.calls, ['chunks-manifest.json', 'start', entry.parts[0].path]);
    const plain = await boot({config: {requiredChunkFiles: []}});
    assert.deepEqual(plain.calls, ['start', 'index.pck']);
}
check().catch(err => { console.error(err); process.exitCode = 1; });
