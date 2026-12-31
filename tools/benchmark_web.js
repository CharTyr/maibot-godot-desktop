// Installed by benchmark_web.py in the temporary browser profile only.
(() => {
    const bench = window.mvBench = {startup: {}, stalls: [], tasks: [], linkWait: [], contextLost: false};
    new PerformanceObserver(list => {
        for (const task of list.getEntries()) {
            bench.stalls.push(task.duration);
            bench.tasks.push([Math.round(task.startTime), Math.round(task.duration)]);
        }
    }).observe({entryTypes: ['longtask']});
    document.addEventListener('webglcontextlost', () => { bench.contextLost = true; }, true);
    if (typeof WebGL2RenderingContext !== 'undefined') {
        // Measure the synchronous LINK_STATUS query, never force an extra flush or query.
        const proto = WebGL2RenderingContext.prototype;
        const get = proto.getProgramParameter;
        proto.getProgramParameter = function(program, kind) {
            if (kind !== this.LINK_STATUS) return get.call(this, program, kind);
            const t = performance.now();
            const result = get.call(this, program, kind);
            bench.linkWait.push([Math.round(t), performance.now() - t]);
            return result;
        };
    }

    // Keep browser callback timestamps and main-canvas submissions on separate timelines.
    // A draw timestamp is the return of the last draw/blit to the default framebuffer
    // in this refresh, before GPU completion and browser compositing.
    let sample = null;
    let lastDraw = null;
    function tick(t) {
        if (window._mvEngineStarted) bench.startup.engine_ms ??= performance.now();
        if (window._mvFirstFrameReady) bench.startup.ms ??= performance.now();
        if (window._mvInputReady) bench.startup.input_ms ??= performance.now();
        if (sample) {
            sample.raf.push(t);
            if (lastDraw !== null) sample.webgl.push(lastDraw);
            lastDraw = null;
        }
        requestAnimationFrame(tick);
    }
    requestAnimationFrame(tick);

    function lostFocus() {
        if (sample) sample.focused = false;
    }
    window.addEventListener('blur', lostFocus);
    document.addEventListener('visibilitychange', lostFocus);

    bench.observeCanvas = (profile = false) => {
        bench.profile = profile;
        const gl = document.querySelector('#canvas').getContext('webgl2');
        let target = gl.getParameter(gl.DRAW_FRAMEBUFFER_BINDING);
        const bind = gl.bindFramebuffer;
        gl.bindFramebuffer = function(kind, buffer) {
            bind.call(this, kind, buffer);
            if (kind !== gl.READ_FRAMEBUFFER) target = buffer;
        };
        const remove = gl.deleteFramebuffer;
        gl.deleteFramebuffer = function(buffer) {
            remove.call(this, buffer);
            if (buffer === target) target = null;
        };
        for (const method of ['drawArrays', 'drawElements', 'drawRangeElements',
                              'drawArraysInstanced', 'drawElementsInstanced', 'blitFramebuffer']) {
            const draw = gl[method];
            gl[method] = function() {
                draw.apply(this, arguments);
                if (sample && profile) {
                    if (method === 'blitFramebuffer') sample.resources.blits++;
                    else sample.resources.draws++;
                }
                if (sample && target === null &&
                    (method !== 'blitFramebuffer' || (arguments[8] & gl.COLOR_BUFFER_BIT))) {
                    lastDraw = performance.now();
                }
            };
        }
    };
    bench.start = () => {
        sample = {raf: [], webgl: [], focused: document.hasFocus() && !document.hidden};
        if (bench.profile) sample.resources = {draws: 0, blits: 0};
        lastDraw = null;
    };
    bench.stop = () => {
        const result = sample;
        sample = null;
        if (lastDraw !== null) result.webgl.push(lastDraw);
        if (result.resources) {
            const bytes = window._mvEngine?.rtenv?.HEAPU8?.byteLength;
            if (bytes) result.resources.wasm_capacity_mib = bytes / 1048576;
        }
        return result;
    };
})();
