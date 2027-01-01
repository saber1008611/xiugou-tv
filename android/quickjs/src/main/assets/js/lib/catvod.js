import host from 'catvod:host';
import {net, local, js, wasm, proxyUrl, link, page} from './net.js';
import {dialog} from './dialog.js';

export {net, local, js, dialog, wasm};
export {proxyUrl, danmakuUrl, openWeb, s2t, t2s, joinUrl, htmlQuery, md5X, sha256X, randomX, aesX, desX, rsaX, link, page} from './net.js';

// QuickJS does not ship the browser UTF-8 decoder. Preserve the native
// buffer:1 byte view (including subarray boundaries) until the script decodes it.
if (typeof globalThis.TextDecoder === 'undefined') {
    globalThis.TextDecoder = class TextDecoder {
        constructor(label = 'utf-8', options = {}) {
            if (!/^utf-?8$/i.test(String(label).trim())) throw new RangeError('Unsupported encoding');
            this.encoding = 'utf-8';
            this.fatal = !!options.fatal;
            this.ignoreBOM = !!options.ignoreBOM;
            this.pending = [];
            this.start = true;
        }

        decode(input = new Uint8Array(), {stream = false} = {}) {
            let bytes = ArrayBuffer.isView(input)
                ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength)
                : new Uint8Array(input);
            if (this.pending.length) {
                const combined = new Uint8Array(this.pending.length + bytes.length);
                combined.set(this.pending);
                combined.set(bytes, this.pending.length);
                bytes = combined;
                this.pending = [];
            }
            let out = '';
            for (let i = 0; i < bytes.length;) {
                const start = i, first = bytes[i++];
                let count = first < 128 ? 0 : first < 194 || first > 244 ? -1 :
                    first < 224 ? 1 : first < 240 ? 2 : 3;
                let cp = count > 0 ? first & (63 >> count) : first;
                let min = first === 224 ? 160 : first === 240 ? 144 : 128;
                let max = first === 237 ? 159 : first === 244 ? 143 : 191;
                while (count > 0 && i < bytes.length && bytes[i] >= min && bytes[i] <= max) {
                    cp = (cp << 6) | (bytes[i++] & 63);
                    min = 128;
                    max = 191;
                    count--;
                }
                if (count > 0 && stream && i === bytes.length) {
                    this.pending = Array.from(bytes.subarray(start));
                    break;
                }
                if (count !== 0) {
                    if (this.fatal) throw new TypeError('Invalid UTF-8');
                    cp = 0xfffd;
                }
                if (!this.start || this.ignoreBOM || cp !== 0xfeff) out += String.fromCodePoint(cp);
                this.start = false;
            }
            if (!stream) this.start = true;
            return out;
        }
    };
}

function bindMethods(spider) {
    const names = new Set(['constructor', ...Object.getOwnPropertyNames(spider)]);
    for (let prototype = Object.getPrototypeOf(spider); prototype !== Object.prototype; prototype = Object.getPrototypeOf(prototype)) {
        for (const name of Object.getOwnPropertyNames(prototype)) {
            if (names.has(name)) continue;
            names.add(name);
            const method = Object.getOwnPropertyDescriptor(prototype, name).value;
            if (typeof method === 'function') Object.defineProperty(spider, name, {value: method.bind(spider), writable: true, configurable: true});
        }
    }
}

export class Spider {
    constructor() {
        this.siteKey = host.siteKey;
        this.net = net;
        this.local = local;
        this.js = js;
        this.wasm = wasm;
        this.dialog = dialog;
        bindMethods(this);
    }

    init(extend) {
    }

    homeContent(filter) {
        return {class: []};
    }

    homeVideoContent() {
        return {list: []};
    }

    categoryContent(tid, pg, filter, extend) {
        return {list: []};
    }

    detailContent(ids) {
        return {list: []};
    }

    searchContent(key, quick, pg = '1') {
        return {list: []};
    }

    playerContent(flag, id, vipFlags) {
        return {};
    }

    liveContent(url) {
        return '';
    }

    manualVideoCheck() {
        return false;
    }

    isVideoFormat(url) {
        return false;
    }

    proxy(params) {
        return [404, 'text/plain', ''];
    }

    action(action) {
        return {};
    }

    danmaku(id, emit) {
        throw new Error('Spider does not support live danmaku');
    }

    destroy() {
    }

    proxyUrl(params = {}, local = true) {
        return proxyUrl(params, local);
    }

    danmakuUrl(id) {
        return host.danmakuUrl(id);
    }

    link(name, target) {
        return link(name, target);
    }

    page(items, pg, limit, total) {
        return page(items, pg, limit, total);
    }

    log(message) {
        console.log(message);
    }
}
