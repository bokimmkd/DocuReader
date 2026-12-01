'use strict';
const root = document.querySelector('main');
const maxBytes = 48 * 1024 * 1024;
const safeTags = new Set('p div section article h1 h2 h3 h4 h5 h6 strong em b i u s sub sup small blockquote ol ul li table tbody thead tr th td br pre code span hr'.split(' '));
const skip = new Set('script style link iframe object embed video audio form input svg math head'.split(' '));
const children = (n, tag) => Array.from(n.getElementsByTagNameNS('*',tag));
const attr = (n,key) => Array.from(n.attributes || []).find(a => a.localName === key)?.value;
function resolvePath(base, href) {
    if (!href || /^(?:[a-z][a-z0-9+.-]*:|\/\/)/i.test(href)) return null;
    try {
        const resolved = new URL(href,'https://document.invalid/' + base);
        return resolved.origin === 'https://document.invalid' ? decodeURIComponent(resolved.pathname.slice(1)) : null;
    } catch { return null; }
}
function xml(text) {
    if (/<!DOCTYPE|<!ENTITY/i.test(text)) {
        // EPUB XHTML commonly supplies an inert HTML5 doctype.
        text = text.replace(/<!DOCTYPE\s+html\s*>/ig, '');
        if (/<!DOCTYPE|<!ENTITY/i.test(text)) throw Error('Unsupported document declaration.');
    }
    const doc = new DOMParser().parseFromString(text,'application/xml');
    if (doc.getElementsByTagName('parsererror').length) throw Error('Invalid document structure.');
    return doc;
}
function node(tag, text) {
    const el = document.createElement(tag);
    if (text != null) el.textContent = text;
    return el;
}
function parseCSV(s) {
    const first = s.match(/^[^\r\n]*/)[0];
    const delimiter = [',',';','\t'].map(d => [d,first.split(d).length]).sort((a,b) => b[1]-a[1])[0][0];
    const table = node('table');
    let row = node('tr'), field = '', quoted = false, closed = false, cells = 0, rows = 0;
    function addField() {
        if (++cells > 100000 || row.children.length >= 100) throw Error('CSV exceeds the cell limit.');
        row.append(node(rows === 0 ? 'th' : 'td',field)); field = ''; closed = false;
    }
    function addRow() {
        addField(); if (++rows > 10000) throw Error('CSV exceeds the row limit.');
        table.append(row); row=node('tr');
    }
    for (let i=0;i<s.length;i++) {
        const c = s[i];
        if (quoted) {
            if (c !== '"') field += c;
            else if (s[i+1] === '"') { field += '"'; i++; }
            else { quoted=false; closed=true; }
        } else if (c === delimiter) addField();
        else if (c === '\r' || c === '\n') { if (c === '\r' && s[i+1] === '\n') i++; addRow(); }
        else if (c === '"' && !field && !closed) quoted=true;
        else if (closed || c === '"') throw Error('Invalid quoted CSV field.');
        else field += c;
    }
    if (quoted) throw Error('Unclosed quoted CSV field.');
    if (field || closed || row.children.length || !rows) addRow();
    return table;
}
function decodeText(bytes) {
    if (bytes[0] === 0xff && bytes[1] === 0xfe) return new TextDecoder('utf-16le').decode(bytes);
    if (bytes[0] === 0xfe && bytes[1] === 0xff) return new TextDecoder('utf-16be').decode(bytes);
    if (bytes.includes(0)) throw Error('Binary content is not supported as text.');
    try { return new TextDecoder('utf-8',{fatal:true}).decode(bytes); }
    catch { return new TextDecoder('windows-1251').decode(bytes); }
}
async function openStructured(type, encoded) {
    const bytes = Uint8Array.from(atob(encoded), c=>c.charCodeAt(0));
    if (type === 'csv' || type === 'txt') {
        const t=decodeText(bytes);
        root.append(type === 'csv' ? parseCSV(t) : node('pre',t));
        return;
    }
    const zip = await JSZip.loadAsync(bytes);
    const parts = Object.values(zip.files).filter(e=>!e.dir);
    let total=0;
    if (parts.length>10000 || parts.some(e => (total+=e._data.uncompressedSize)>maxBytes || (e.unsafeOriginalName && e.unsafeOriginalName !== e.name))) throw Error('Archive exceeds the supported limits.');
    async function part(path) {
        const f=path && zip.file(path); if (!f) throw Error('A required document part is missing.');
        return xml(await f.async('string'));
    }
    async function render(source, parent, filename, odt=false, depth=0) {
        if (depth>100) throw Error('Document nesting is too deep.');
        if (source.nodeType===3) { parent.append(document.createTextNode(source.data)); return; }
        if (source.nodeType!==1 || skip.has(source.localName)) return;
        const tag=source.localName;
        if (tag==='img' || tag==='image') {
            const path=resolvePath(filename,attr(source,'src') || attr(source,'href'));
            const f=path && zip.file(path);
            const ext=path?.split('.').pop()?.toLowerCase();
            const mime={png:'image/png',jpg:'image/jpeg',jpeg:'image/jpeg',webp:'image/webp'}[ext];
            if (mime && f) { const img=node('img'); img.src='data:'+mime+';base64,'+await f.async('base64'); parent.append(img); }
            return;
        }
        const mapped=odt ? ({'h':'h2','table-row':'tr','table-cell':'td','list':'ul','list-item':'li','line-break':'br'}[tag] || tag) : tag;
        if (odt && tag==='s') { parent.append(' '.repeat(Math.min(256,Number(attr(source,'c'))||1))); return; }
        const el=safeTags.has(mapped) ? node(mapped) : parent;
        if (el!==parent) parent.append(el);
        for (const child of source.childNodes) await render(child,el,filename,odt,depth+1);
    }
    if (type==='epub') {
        if (zip.file('META-INF/encryption.xml')) throw Error('Encrypted EPUB resources are not supported.');
        const container=await part('META-INF/container.xml');
        const file=attr(children(container,'rootfile')[0],'full-path');
        const pkg=await part(file);
        const manifest=new Map(children(pkg,'item').map(n=>[attr(n,'id'),resolvePath(file,attr(n,'href'))]));
        const spine=children(pkg,'itemref');
        if (spine.length>300 || !spine.length) throw Error('Unsupported EPUB spine.');
        for (const item of spine) {
            const path=manifest.get(attr(item,'idref')), chapter=await part(path);
            const section=node('section'); root.append(section);
            await render(children(chapter,'body')[0],section,path);
        }
    } else if (type==='odt') {
        const content=await part('content.xml'); await render(children(content,'body')[0],root,'content.xml',true);
    } else if (type==='pptx') {
        const file='ppt/presentation.xml', pres=await part(file);
        const rel=await part('ppt/_rels/presentation.xml.rels');
        const targets=new Map(children(rel,'Relationship').map(n=>[attr(n,'Id'),resolvePath(file,attr(n,'Target'))]));
        const slides=children(pres,'sldId');
        if (!slides.length || slides.length>300) throw Error('Unsupported slide count.');
        for (const [index,s] of slides.entries()) {
            const id=s.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships','id');
            const slide=await part(targets.get(id)), section=node('section');
            section.append(node('h2','Slide '+(index+1)));
            for (const p of children(slide,'p')) section.append(node('p',children(p,'t').map(t=>t.textContent).join('')));
            root.append(section);
        }
    }
}
(async()=>{
    try {
        const type=document.documentElement.dataset.format;
        const data=await window.webkit.messageHandlers.documentBytes.postMessage(type);
        await openStructured(type,data);
        document.querySelector('#loading').remove();
    } catch(e) { root.replaceChildren(); document.querySelector('#loading').textContent='Cannot open document. '+e.message; }
})();
window.WBook = (() => {
    let paged = true;
    function span() { return Math.max(0,paged ? root.scrollWidth-root.clientWidth : root.scrollHeight-root.clientHeight); }
    function progress() { const d=span(); return d ? Math.min(1,Math.max(0,(paged ? root.scrollLeft : root.scrollTop)/d)) : 0; }
    function go(fraction) {
        const offset=Math.max(0,Math.min(1,fraction))*span();
        if (paged) root.scrollLeft=Math.min(span(),Math.round(offset/root.clientWidth)*root.clientWidth);
        else root.scrollTop=offset;
    }
    function turn(n) { root.scrollBy({left:paged ? n*root.clientWidth : 0,top:paged ? 0 : n*root.clientHeight,behavior:'smooth'}); }
    function configure(o) {
        paged=!o.scroll;
        const fg={Dark:'#eee',Sepia:'#413429',Light:'#182132'}, bg={Dark:'#171717',Sepia:'#f5ebd5',Light:'#fff'};
        document.body.style.cssText='margin:0;overflow:hidden';
        document.body.style.background=bg[o.theme]||'';
        document.body.style.color=fg[o.theme]||'';
        const m={Narrow:12,Normal:22,Wide:36}[o.margins];
        root.style.cssText='box-sizing:border-box;height:100dvh;width:100%;overflow:auto;padding:12px '+m+'px;font-family:Georgia,serif;font-size:'+o.font+'px;line-height:'+({Compact:1.2,Comfortable:1.48,Wide:1.8}[o.spacing])+';';
        if(paged){root.style.columnWidth=(root.clientWidth-2*m)+'px';root.style.columnGap=(2*m)+'px';root.style.columnFill='auto';root.style.overflowY='hidden';}
        for(const p of root.querySelectorAll('p')) p.style.lineHeight='inherit';
    }
    return {progress,go,turn,configure};
})();
