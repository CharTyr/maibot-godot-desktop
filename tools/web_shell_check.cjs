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
    response, part = new Response('pck'), start, reducedMotion = false,
    computedLoaderOpacity = () => '1', AudioCtx,
    locks = {request: async (name, opts, run) => run({name})}} = {}) {
    const calls = [], elements = {}, timers = [], rafs = [], listeners = {}, docListeners = {};
    const vvListeners = {};
    class Classes extends Set { remove(name) { this.delete(name); } }
    const document = {
        visibilityState: 'visible',
        activeElement: null,
        body: {appendChild(el) { el.isConnected = true; }},
        addEventListener(name, cb) { (docListeners[name] ??= []).push(cb); },
        getElementById(id) {
            return elements[id] ??= {
                id,
                classList: new Classes(),
                elListeners: {},
                lastFocusOpts: null,
                hasAttribute: () => true,
                isConnected: true,
                remove() { this.isConnected = false; },
                focus(opts) { this.lastFocusOpts = opts ?? null; document.activeElement = this; },
                removeAttribute() {},
                addEventListener(name, cb) {
                    (this.elListeners[name] ??= []).push(cb);
                    this[name] = cb;
                },
                dispatch(name, ev = {}) {
                    for (const cb of (this.elListeners[name] || [])) cb(ev);
                },
            };
        },
    };
    let nextTimerId = 1;
    const timerMap = new Map();
    const window = {
        MAIVALLEY_CONFIG: config,
        scrollX: 0,
        scrollY: 0,
        scrollTo(x, y) { this.scrollX = x; this.scrollY = y; calls.push(`scrollTo:${x},${y}`); },
        visualViewport: {
            addEventListener(name, cb) { (vvListeners[name] ??= []).push(cb); },
        },
        matchMedia: (q) => ({matches: reducedMotion && /prefers-reduced-motion:\s*reduce/.test(q)}),
        getComputedStyle: (el) => ({opacity: el === elements['mv-loader'] ? String(computedLoaderOpacity()) : '1'}),
        requestAnimationFrame(cb) { rafs.push(cb); return rafs.length; },
        AudioContext: AudioCtx,
        location: {href: 'https://site.test/game/', reload() { calls.push('reload'); }},
        addEventListener(name, cb) { (listeners[name] ??= []).push(cb); },
        setTimeout(cb) {
            const id = nextTimerId++;
            const wrapped = () => {
                if (!timerMap.has(id)) return;
                timerMap.delete(id);
                cb();
            };
            timerMap.set(id, wrapped);
            timers.push(wrapped);
            return id;
        },
        clearTimeout(id) { timerMap.delete(id); },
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
    return {window, document, calls, elements, timers, rafs, listeners, docListeners, vvListeners};
}

function failed(page, reason) {
    const {window, elements} = page;
    assert.equal(window._mvReady, false);
    assert.ok(elements['mv-retry-slot'].classList.has('is-visible'));
    assert.match(elements['mv-notice'].textContent, reason);
}

async function check() {
    // Static mobile-native, accessibility, reduced-motion & anti-truncation CSS contracts.
    assert.match(shell, /<meta name="viewport"[^>]*viewport-fit=cover/);
    assert.match(shell, /<meta name="viewport"[^>]*interactive-widget=resizes-content/);
    assert.doesNotMatch(shell, /user-scalable\s*=\s*no/i);
    assert.doesNotMatch(shell, /maximum-scale\s*=\s*1(\.0)?\b/i);
    assert.match(shell, /height:\s*100dvh;/);
    assert.match(shell, /#canvas\s*\{[^}]*position:\s*fixed;[^}]*inset:\s*0;/);
    assert.match(shell, /<canvas id="canvas"[^>]*tabindex="0"[^>]*\binert\b/);
    assert.match(shell, /<span id="mv-status-bytes"[^>]*aria-hidden="true">/);
    assert.match(shell, /<div id="mv-notice"[^>]*role="alert">/);
    assert.match(shell, /-webkit-text-size-adjust:\s*100%;/);
    assert.match(shell, /@media\s*\(hover:\s*hover\)\s*and\s*\(pointer:\s*fine\)/);
    assert.match(shell, /@media\s*\(pointer:\s*coarse\)[\s\S]*?#mv-retry-btn[\s\S]*?min-height:\s*44px;/);
    assert.match(shell, /@media\s*\(prefers-reduced-motion:\s*reduce\)/);
    assert.match(shell, /#mv-notice\s*\{[^}]*user-select:\s*text;/);
    assert.match(shell, /#mv-retry-btn\s*\{[^}]*touch-action:\s*manipulation;/);
    assert.doesNotMatch(shell, /\.mv-title\s*\{[^}]*text-overflow:\s*ellipsis;/);
    assert.match(shell, /<strong>松开导入家园存档<\/strong>/);
    assert.match(shell, /id="mv-busy-pill"[^>]*role="status"[^>]*aria-live="polite"/);
    assert.match(shell, /@keyframes\s+mv-dot-hop/);

    const busy = await boot({locks: {request: async (name, opts, run) => {
        assert.equal(name, 'mai-valley-idbfs');
        assert.equal(opts.ifAvailable, true);
        return run(null);
    }}});
    failed(busy, /另一个标签页/);
    assert.equal(busy.calls.length, 0);
    // Verify compositor-thread busy status pill lifecycle
    assert.equal(typeof busy.window._mvSetBusyStatus, 'function');
    busy.window._mvBootError = '';
    busy.elements['mv-busy-bar-fill'].style = {};
    busy.window._mvSetBusyStatus(true, '编译光影 (3/9)', 84);
    assert.ok(busy.elements['mv-busy-pill'].classList.has('is-active'));
    assert.equal(busy.elements['mv-busy-text'].textContent, '编译光影 (3/9)');
    assert.equal(busy.elements['mv-busy-pct'].textContent, '84%');
    assert.equal(busy.elements['mv-busy-bar-fill'].style.transform, 'scaleX(0.840)');
    busy.window._mvSetBusyStatus(false);
    assert.ok(!busy.elements['mv-busy-pill'].classList.has('is-active'));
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
    // Single-part identity .wasm returns the exact native fetch Response untouched (preserving response.url for V8 code cache).
    const wasmPart = new Response('wasm', {headers: {'content-type': 'application/wasm'}});
    Object.defineProperty(wasmPart, 'url', {value: 'https://example.com/chunks/index.wasm.00.abcdef123456.wasm'});
    const wasmEntry = {encoding: 'identity', mime: 'application/wasm', size: 4, compressedBytes: 4,
        parts: [{path: 'chunks/index.wasm.00.abcdef123456.wasm', size: 4}]};
    let fetchedWasmResp = null;
    const directWasm = await boot({
        config: {requiredChunkFiles: ['index.wasm']},
        files: {version: 3, files: {'index.wasm': wasmEntry}},
        part: wasmPart,
        async start(win) { fetchedWasmResp = await win.fetch('index.wasm'); },
    });
    assert.equal(fetchedWasmResp, wasmPart);
    assert.equal(fetchedWasmResp.url, 'https://example.com/chunks/index.wasm.00.abcdef123456.wasm');
    assert.deepEqual(directWasm.calls, ['chunks-manifest.json', 'start', wasmEntry.parts[0].path]);
    const plain = await boot({config: {requiredChunkFiles: []}});
    assert.deepEqual(plain.calls, ['start', 'index.pck']);

    // Completion can arrive in either order. No timer can replace a successful signal.
    const slow = valid.window;
    assert.equal(valid.elements.canvas.inert, true);
    assert.notEqual(valid.document.activeElement, valid.elements.canvas);
    valid.timers.forEach(cb => cb());
    assert.equal(slow._mvEngineStarted, true);
    assert.equal(slow._mvFirstFrameReady, false);
    assert.equal(slow._mvReady, false);
    slow._mvNotifyFirstFrame();
    assert.equal(slow._mvReady, false);
    assert.equal(valid.elements.canvas.inert, true);
    slow._mvNotifyInputReady();
    assert.equal(slow._mvReady, true);
    assert.equal(valid.elements.canvas.inert, false);
    assert.equal(valid.document.activeElement, valid.elements.canvas);
    assert.deepEqual(valid.elements.canvas.lastFocusOpts, {preventScroll: true});
    assert.equal(valid.elements['mv-progress'].value, 100);
    assert.ok(valid.elements['mv-loader'].classList.has('is-hidden'));
    valid.timers.splice(0).forEach(cb => cb());
    assert.equal(valid.elements['mv-loader'].isConnected, false);

    // Double-rAF + transitionend removes #mv-loader immediately after compositor fade or main-thread hitch.
    let loaderOpacity = '0.45';
    const hitched = await boot({computedLoaderOpacity: () => loaderOpacity});
    hitched.window._mvNotifyFirstFrame();
    hitched.window._mvNotifyInputReady();
    assert.equal(hitched.elements['mv-loader'].isConnected, true);
    assert.equal(hitched.rafs.length, 1);
    hitched.rafs.shift()();
    assert.equal(hitched.rafs.length, 1);
    loaderOpacity = '0';
    hitched.rafs.shift()();
    assert.equal(hitched.elements['mv-loader'].isConnected, false);

    const viaTransitionEnd = await boot();
    viaTransitionEnd.window._mvNotifyFirstFrame();
    viaTransitionEnd.window._mvNotifyInputReady();
    assert.equal(viaTransitionEnd.elements['mv-loader'].isConnected, true);
    viaTransitionEnd.elements['mv-loader'].dispatch('transitionend', {target: viaTransitionEnd.elements['mv-loader']});
    assert.equal(viaTransitionEnd.elements['mv-loader'].isConnected, false);

    // The selector is usable before the background island finishes booting.
    const emitDrag = (type) => {
        const dt = {dropEffect: 'uninitialized'};
        let prevented = false;
        for (const cb of (valid.listeners[type] || [])) {
            cb({dataTransfer: dt, preventDefault() { prevented = true; }});
        }
        return {dt, prevented};
    };
    const blockedOver = emitDrag('dragover');
    assert.equal(blockedOver.prevented, true);
    assert.equal(blockedOver.dt.dropEffect, 'none');
    assert.ok(!valid.elements['mv-drop-banner'].classList.has('is-active'));

    slow._mvSetSaveDropEnabled(true);
    emitDrag('dragenter');
    assert.ok(valid.elements['mv-drop-banner'].classList.has('is-active'));
    emitDrag('dragenter');
    emitDrag('dragleave');
    assert.ok(valid.elements['mv-drop-banner'].classList.has('is-active'));
    const activeOver = emitDrag('dragover');
    assert.equal(activeOver.dt.dropEffect, 'copy');
    emitDrag('dragleave');
    assert.ok(!valid.elements['mv-drop-banner'].classList.has('is-active'));
    emitDrag('dragenter');
    assert.ok(valid.elements['mv-drop-banner'].classList.has('is-active'));
    emitDrag('drop');
    assert.ok(!valid.elements['mv-drop-banner'].classList.has('is-active'));

    emitDrag('dragenter');
    assert.ok(valid.elements['mv-drop-banner'].classList.has('is-active'));
    slow._mvBootFailed('preview_failed');
    assert.ok(!valid.elements['mv-drop-banner'].classList.has('is-active'));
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
    assert.equal(broken.elements['mv-status-text'].textContent, '未能启动 MaiValley');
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

    // Slow-boot stall detection: advancing compile progress postpones the retry button;
    // only a genuine stall reveals it, and resumed progress hides it again.
    const slowCompile = await boot();
    assert.equal(slowCompile.timers.length, 1);
    const firstSlowTimer = slowCompile.timers.shift();
    slowCompile.window._mvBootCompileProgress(49, 50);
    assert.equal(slowCompile.elements['mv-status-text'].textContent, '正在准备游戏脚本 98%');
    // The earlier timer was cancelled by progress advancement, so firing it does NOT show retry.
    firstSlowTimer();
    assert.ok(!slowCompile.elements['mv-retry-slot'].classList.has('is-visible'));
    // A true stall past the renewed timeout reveals retry, and subsequent progress hides it again.
    assert.equal(slowCompile.timers.length, 1);
    slowCompile.timers.shift()();
    assert.ok(slowCompile.elements['mv-retry-slot'].classList.has('is-visible'));
    slowCompile.window._mvBootCompileProgress(50, 50);
    assert.ok(!slowCompile.elements['mv-retry-slot'].classList.has('is-visible'));
    slowCompile.window._mvNotifyFirstFrame();
    slowCompile.window._mvNotifyInputReady();
    assert.equal(slowCompile.window._mvReady, true);

    // WebAudio ('suspended' & iOS 'interrupted'), visualViewport scroll reset, and WebGL2 context loss lifecycle.
    let resumes = 0;
    function FakeAudioCtx() {
        this.state = 'suspended';
        this.resume = () => {
            resumes += 1;
            this.state = 'running';
            return Promise.resolve();
        };
    }
    const lifecycle = await boot({AudioCtx: FakeAudioCtx});
    const ctx1 = new lifecycle.window.AudioContext();
    const ctxClosed = new lifecycle.window.AudioContext();
    ctxClosed.state = 'closed';
    // Foreground focus/visibility before any user gesture must NOT call resume() (zero autoplay console warnings).
    for (const cb of (lifecycle.listeners.focus || [])) cb();
    for (const cb of (lifecycle.docListeners.visibilitychange || [])) cb();
    assert.equal(resumes, 0);
    // First user gesture unlocks and resumes suspended context, and prunes closed contexts.
    for (const cb of (lifecycle.listeners.pointerdown || [])) cb();
    assert.equal(resumes, 1);
    assert.equal(ctx1.state, 'running');
    // Simulate iOS Safari lock-screen / phone-call interruption -> tab foreground auto-resumes!
    ctx1.state = 'interrupted';
    lifecycle.document.visibilityState = 'hidden';
    for (const cb of (lifecycle.docListeners.visibilitychange || [])) cb();
    assert.equal(resumes, 1);
    lifecycle.window.scrollX = 0;
    lifecycle.window.scrollY = 18;
    lifecycle.document.visibilityState = 'visible';
    for (const cb of (lifecycle.docListeners.visibilitychange || [])) cb();
    assert.equal(resumes, 2);
    assert.equal(ctx1.state, 'running');
    assert.equal(lifecycle.window.scrollY, 0);
    assert.ok(lifecycle.calls.includes('scrollTo:0,0'));
    // Mobile virtualViewport keyboard scroll drift snaps back to (0, 0).
    lifecycle.window.scrollY = 24;
    for (const cb of (lifecycle.vvListeners.scroll || [])) cb();
    assert.equal(lifecycle.window.scrollY, 0);
    // WebGL2 context loss flushes kernel lifecycle hook, marks canvas inert, and surfaces Millennium recovery notice.
    lifecycle.window._mvNotifyFirstFrame();
    lifecycle.window._mvNotifyInputReady();
    assert.equal(lifecycle.window._mvReady, true);
    const lifecycleEvents = [];
    lifecycle.window._mvKernelLifecycleCb = (tag) => lifecycleEvents.push(tag);
    let lostPrevented = false;
    lifecycle.elements.canvas.dispatch('webglcontextlost', {preventDefault() { lostPrevented = true; }});
    assert.equal(lostPrevented, true);
    assert.deepEqual(lifecycleEvents, ['visibility_hidden']);
    failed(lifecycle, /WebGL2 画面连接已中断/);
    assert.equal(lifecycle.elements.canvas.inert, true);
    assert.equal(lifecycle.document.activeElement, lifecycle.elements['mv-retry-btn']);
}
check().catch(err => { console.error(err); process.exitCode = 1; });
