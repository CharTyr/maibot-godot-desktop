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
    response, part = new Response('pck'), start,
    locks = {request: async (name, opts, run) => run({name})}} = {}) {
    const calls = [], elements = {}, timers = [];
    class Classes extends Set { remove(name) { this.delete(name); } }
    const document = {body: {appendChild(el) { el.isConnected = true; }}, getElementById(id) {
        return elements[id] ??= {classList: new Classes(), hasAttribute: () => true,
            isConnected: true, remove() { this.isConnected = false; },
            focus() { document.activeElement = this; },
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
    launch(window, document, {locks}, Engine, {}, false, {warn() {}, error() {}});
    await tick();
    return {window, document, calls, elements, timers};
}

function failed(page, reason) {
    const {window, elements} = page;
    assert.equal(window._mvReady, false);
    assert.ok(elements['mv-retry-slot'].classList.has('is-visible'));
    assert.match(elements['mv-notice'].textContent, reason);
}

async function check() {
    const busy = await boot({locks: {request: async (name, opts, run) => {
        assert.equal(name, 'mai-valley-idbfs');
        assert.equal(opts.ifAvailable, true);
        return run(null);
    }}});
    failed(busy, /另一个标签页/);
    assert.deepEqual(busy.calls, []);
    const unsupported = await boot({locks: null});
    failed(unsupported, /Web Locks/);
    assert.deepEqual(unsupported.calls, []);
    let released = false;
    const held = await boot({locks: {request: async (name, opts, run) => {
        await run({name});
        released = true;
    }}});
    assert.equal(held.window._mvEngineStarted, true);
    assert.equal(released, false);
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

    // Completion can arrive in either order. No timer can replace a successful signal.
    const slow = valid.window;
    valid.timers.forEach(cb => cb());
    assert.equal(slow._mvEngineStarted, true);
    assert.equal(slow._mvFirstFrameReady, false);
    assert.equal(slow._mvReady, false);
    slow._mvNotifyFirstFrame();
    assert.equal(slow._mvReady, false);
    slow._mvNotifyInputReady();
    assert.equal(slow._mvReady, true);
    assert.ok(valid.elements['mv-loader'].classList.has('is-hidden'));
    valid.timers.splice(0).forEach(cb => cb());
    assert.equal(valid.elements['mv-loader'].isConnected, false);

    // The selector is usable before the background island finishes booting.
    slow._mvSetSaveDropEnabled(true);
    slow._mvBootFailed('preview_failed');
    valid.timers.forEach(cb => cb());
    slow._mvNotifyInputReady();
    slow._mvBootFailed('stale_error');
    failed(valid, /preview_failed/);
    assert.ok(!valid.elements['mv-loader'].classList.has('is-hidden'));
    assert.equal(valid.elements['mv-loader'].isConnected, true);
    assert.equal(slow._mvSaveDropEnabled, false);
    assert.equal(slow._mvInputReady, false);
    assert.equal(valid.elements.canvas.inert, true);
    assert.equal(valid.document.activeElement, valid.elements['mv-retry-btn']);

    const broken = await boot({start(w, opts) {
        w._mvBootFailed('missing_module');
        opts.onProgress(500, 500);
        w._mvNotifyFirstFrame();
        w._mvNotifyInputReady();
    }});
    failed(broken, /missing_module/);
    assert.equal(broken.elements['mv-status-text'].textContent, '未能启动麦麦谷');
    assert.equal(broken.window._mvFirstFrameReady, false);
    assert.equal(broken.window._mvInputReady, false);
    broken.elements['mv-retry-btn'].click();
    assert.equal(broken.calls.at(-1), 'reload');
    let finish;
    const retry = await boot({start(w) {
        w._mvNotifyFirstFrame();
        w._mvNotifyInputReady();
        return new Promise(resolve => { finish = resolve; });
    }});
    broken.window._mvNotifyFirstFrame();
    broken.timers.forEach(cb => cb());
    assert.equal(retry.window._mvReady, false);
    finish();
    await tick();
    assert.equal(retry.window._mvReady, true);
    retry.window._mvBootFailed('during_fade');
    retry.timers.splice(0).forEach(cb => cb());
    failed(retry, /during_fade/);
    assert.equal(retry.elements['mv-loader'].isConnected, true);
    failed(broken, /missing_module/);
    const rejected = await boot({start() { throw new Error('bad wasm'); }});
    failed(rejected, /bad wasm/);
}
check().catch(err => { console.error(err); process.exitCode = 1; });
