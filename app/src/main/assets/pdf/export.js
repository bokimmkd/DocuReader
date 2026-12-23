/* Trusted offline PDF renderer. No document scripts, remote services or print UI. */
(async function(){
 'use strict';
 window.wReaderPdf={state:'loading'};
 try {
  const data=await(await fetch('/export/current')).json();
  const holder=document.getElementById('document');
  const parsed=new DOMParser().parseFromString(data.html,'text/html');
  parsed.querySelectorAll('script,iframe,object,embed,link,base,meta,form,input,button').forEach(n=>n.remove());
  parsed.querySelectorAll('*').forEach(n=>Array.from(n.attributes).forEach(a=>{
   if(/^on/i.test(a.name)||a.name==='href'||a.name==='srcdoc')n.removeAttribute(a.name);
  }));
  const style=document.createElement('style');style.textContent=data.css.replace(/@media\s+print/g,'@media all');document.head.appendChild(style);
  const override=document.createElement('style');override.textContent=`
   html,body{background:#fff!important;color:#172338!important;margin:0!important;padding:0!important}
   #document{width:${data.width}px;margin:0;padding:0;overflow:visible}
   #document,#document *,.wreader-pdf-page,.wreader-pdf-page *{font-family:WReaderSans!important}
   #content{zoom:1!important;transform:none!important;min-height:0!important}
   #viewport{overflow:visible!important;width:auto!important}
   /* Office snapshots can carry the system-print fit zoom. Direct PDF owns
      fitting via windowWidth; inherited CSS zoom moves html2canvas paint
      coordinates far outside the page even though PDF text extraction passes. */
   table.sheet{zoom:1!important;transform:none!important}
   table.sheet[data-preserve-columns]{max-width:none!important;border-collapse:separate!important}
   table.sheet[data-preserve-columns] td{min-width:0!important;max-width:none!important;overflow-wrap:normal!important}
   .docx-wrapper{padding:0!important;background:#fff!important}
   .docx-wrapper>section.docx{box-shadow:none!important;margin:0!important;min-height:0!important;height:auto!important;overflow:visible!important;max-width:100%!important}
   .image img,.slide img{max-height:none!important;height:auto;max-width:100%}
   #sheetbar,#status,#notice{display:none!important}
  `;document.head.appendChild(override);
  holder.appendChild(document.importNode(parsed.body,true));
  await Promise.all(Array.from(holder.querySelectorAll('img')).map(img=>img.decode()));
  const layout=data.layout, word=holder.querySelector('.docx-wrapper>section.docx');
  const metadataRoot=holder.querySelector('#content'), grid=holder.querySelector('table.sheet');
  const mm=25.4/96;
  const paper={A4:[210,297],A5:[148,210],Letter:[215.9,279.4],Legal:[215.9,355.6]};
  let format='a4', margin=[10,10,10,10];
  if(layout){
   const source=metadataRoot?.dataset||{};
   const inMM=v=>parseFloat(v)*(String(v).endsWith('pt')?25.4/72:mm);
   const dims=word?[inMM(word.style.width),inMM(word.style.minHeight)]:
    paper[({1:'Letter',5:'Legal',9:'A4',11:'A5'})[source.paper]];
   const usable=dims&&dims.every(v=>Number.isFinite(v)&&v>=50&&v<=1200);
   format=paper[layout.paper]||(usable?dims.slice():paper.A4.slice());
   const auto=word?!!(usable&&dims[0]>dims[1]):
    (source.orientation==='landscape'||(source.orientation!=='portrait'&&grid&&grid.offsetWidth>grid.offsetHeight&&grid.offsetWidth>718));
   data.landscape=layout.orientation==='Auto'?!!auto:layout.orientation==='Landscape';
   if(layout.margin==='Narrow')margin.fill(5);
   if(layout.margin==='Original'){
    let orig=word?['Top','Right','Bottom','Left'].map(k=>inMM(word.style['padding'+k])):
     (source.margins?JSON.parse(source.margins):null);
    if(orig&&orig.length===4&&orig.every(x=>Number.isFinite(x)&&x>=0))margin=orig;
   }
  }
  const doc=new window.jspdf.jsPDF({orientation:data.landscape?'landscape':'portrait',unit:'mm',format,compress:true,putOnlyUsedFonts:true});
  const [mt,mr,mb,ml]=margin;
  const areaW=doc.internal.pageSize.getWidth()-ml-mr,areaH=doc.internal.pageSize.getHeight()-mt-mb;
  if(areaW<25||areaH<25)throw Error('Margins leave too little space. Choose Normal or Narrow.');
  if(layout){
   data.width=Math.round(areaW/mm);
   holder.style.width=data.width+'px';
   if(word){
    // Word section padding represents the paper margins. Count it once.
    for(const section of holder.querySelectorAll('.docx-wrapper>section.docx')){
     section.style.setProperty('width','100%','important');
     section.style.setProperty('padding','6px 12px','important');
    }
   }
  }
  const fonts=[['NotoSans-Regular','WReaderSans','normal'],['NotoSans-Bold','WReaderSans','bold'],['NotoSans-Italic','WReaderSans','italic'],['NotoSans-BoldItalic','WReaderSans','bolditalic'],['NotoSansMath-Regular','WReaderMath','normal'],['NotoSansSymbols-Regular','WReaderSymbols','normal'],['NotoSansSymbols2-Regular','WReaderSymbols2','normal']];
  // Use the extra font only when needed. The PDF library takes 16-bit
  // glyph keys, so the derived font has its own temporary private-use cmap.
  const hasEmoji=/[\u{1F000}-\u{1FAFF}]/u.test(holder.textContent);
  if(hasEmoji){
   fonts.push(['WReaderEmoji-Regular','WReaderEmoji','normal']);
   override.textContent+="@font-face{font-family:WReaderEmoji;src:url(fonts/WReaderEmoji-Regular.ttf)}";
  }
  for(const [file,family,style]of fonts){
  const bytes=new Uint8Array(await(await fetch('fonts/'+file+'.ttf')).arrayBuffer());
   let binary='';for(let i=0;i<bytes.length;i+=16384)binary+=String.fromCharCode.apply(null,bytes.subarray(i,i+16384));
   doc.addFileToVFS(file+'.ttf',binary);doc.addFont(file+'.ttf',family,style);
  }
  const families=['WReaderSans','WReaderMath','WReaderSymbols','WReaderSymbols2'];
  const emojiIndex=families.length;
  if(hasEmoji)families.push('WReaderEmoji');
  const metadata=families.map(f=>doc.getFont(f,'normal').metadata);
  const walker=document.createTreeWalker(holder,NodeFilter.SHOW_TEXT);const nodes=[];
  while(walker.nextNode()){if(!walker.currentNode.parentElement.closest('style,script'))nodes.push(walker.currentNode);if(nodes.length>50000)throw Error('This document has too much text to export.');}
  for(const node of nodes){
   const groups=[];let family=0,run='';
   for(const ch of node.nodeValue){
    const cp=ch.codePointAt(0);let selected=0,encoded=ch;
    if(cp>=32&&!(cp>=0x200b&&cp<=0x200f)&&!(cp>=0xfe00&&cp<=0xfe0f)){
     if(hasEmoji && cp>=0x1F000 && cp<0x1FB00){
      const alias=cp-0x1F000+0xE000;
      selected=metadata[emojiIndex].characterToGlyph(alias)>0?emojiIndex:-1;
      encoded=String.fromCharCode(alias);
     }else selected=cp>65535?-1:metadata.findIndex((m,i)=>i!==emojiIndex && m.characterToGlyph(cp)>0);
     if(selected<0)throw Error('Some characters need a different PDF font. Use Print and choose Save as PDF for this document.');
    }
    if(selected!==family&&run){groups.push([family,run]);run='';}family=selected;run+=encoded;
   }
   if(run)groups.push([family,run]);
   if(groups.some(g=>g[0]!==0)){
    const fragment=document.createDocumentFragment();for(const [f,text]of groups){const span=document.createElement('span');span.style.setProperty('font-family',families[f],'important');if(f){span.style.fontWeight='normal';span.style.fontStyle='normal';}span.textContent=text;fragment.appendChild(span);}node.replaceWith(fragment);
   }
  }
  await document.fonts.ready;
  doc.setFont('WReaderSans','normal');
  const options={x:0,y:0,width:areaW,windowWidth:data.width,
   margin:margin.slice(),autoPaging:'text',fontFaces:[],
   html2canvas:{backgroundColor:'#ffffff',logging:false,useCORS:false,allowTaint:false,windowWidth:data.width}};
  if(layout&&word){
   // Force layout after the PDF fonts are actually used, then measure unzoomed content.
   void holder.offsetHeight;await document.fonts.ready;
   const width=Math.max(data.width,holder.scrollWidth);
   if(layout.scale==='Original'&&width>data.width+1)throw Error('Word content is wider than the page. Choose Fit width.');
   const factor=Math.min(areaW/width,layout.scale==='Page'?areaH/(holder.scrollHeight+8):Infinity);
   if(factor<mm*.15)throw Error('Content would be too small. Choose Fit width.');
   options.width=data.width*factor;
   const extra=(areaW-options.width)/2;
   options.margin=[mt,mr+extra,mb,ml+extra];
  }
  const tables=holder.querySelectorAll('table');
  const sheet=word?null:holder.querySelector('table.sheet')||(tables.length===1&&holder.textContent.trim()===tables[0].textContent.trim()?tables[0]:null);
  let ends=[];
  if(sheet){
   const tile=layout && (layout.scale==='Rows'||layout.scale==='Original');
   // Paginate complete row groups before painting. Generic canvas auto-paging can lose a row at a boundary.
   const rowList=Array.from(sheet.tBodies).flatMap(b=>Array.from(b.rows));
   const width=Math.ceil(Math.max(sheet.scrollWidth,sheet.getBoundingClientRect().width));
   // Wide spreadsheets must fit the *full set of columns* to the selected A4
   // page width; a smaller page in CSS pixels does not mean dropped columns.
   // Keep the page orientation (portrait/landscape) the user selected.
   let fitWidth=Math.max(data.width,width);
   if(!Number.isFinite(width)||width<=0||fitWidth>8192)
    throw Error('This sheet exceeds the safe 8192-pixel PDF export width.');
   if(data.fitSheetToPage){
    const height=sheet.getBoundingClientRect().height;
    // Fit both dimensions with a small rounding allowance; never reflow columns.
    fitWidth=Math.max(fitWidth,(height+16)*(areaW)/(areaH));
    if(!Number.isFinite(fitWidth)||fitWidth>8192)throw Error('This worksheet is too long to fit legibly on one page. Turn off Fit sheet to one page.');
   }
   holder.style.width=fitWidth+'px';
   options.windowWidth=fitWidth;
   options.html2canvas.windowWidth=fitWidth;
   const groups=[];
   for(let start=0;start<rowList.length;){
    let end=start+1;
    for(let i=start;i<end;i++)for(const cell of rowList[i].cells)end=Math.min(rowList.length,Math.max(end,i+cell.rowSpan));
    groups.push(rowList.slice(start,end));start=end;
   }
   const template=sheet.cloneNode(false);template.style.width=width+'px';
   const savedColumns=Array.from(sheet.children).filter(n=>n.tagName==='COLGROUP');
   // For wide, text-only Excel grids paint the cells in source order. Canvas
   // paint order (positioned spans, wrapped headers) is not reading order.
   // Keep the existing HTML renderer for images, rich content and row spans.
   function paintGrid(){
    if(!sheet.matches('table.sheet[data-preserve-columns]')||
       savedColumns.length!==1||(!tile&&!hasEmoji&&savedColumns[0].children.length<20)||
       sheet.querySelector('img,svg,canvas,td[rowspan]:not([rowspan="1"])'))return false;
    const col=Array.from(savedColumns[0].children,c=>parseFloat(c.style.width));
    if(col.some(x=>!(x>0)))return false;
    const sheetWidth=col.reduce((a,b)=>a+b,0);
    const rgb=s=>(s.match(/\d+/g)||[]).slice(0,3).map(Number);
    const rows=[];let height=0;
    // Measure with the embedded fonts, not the device font or reader zoom.
    for(const tr of rowList){
     const cells=[];let h=Math.max(26,parseFloat(tr.style.height)||0),i=0,x=0;
     for(const td of tr.cells){
      if(td.tagName==='TH')continue;
      const w=col.slice(i,i+td.colSpan).reduce((a,b)=>a+b,0);
      i+=td.colSpan;
      const css=getComputedStyle(td),text=td.textContent;
      const size=parseFloat(css.fontSize);
      const style=(Number(css.fontWeight)>=600?'bold':'')+(css.fontStyle==='italic'?'italic':'')||'normal';
      // The font walker wraps a symbol-only value in one span.
      if(td.children.length && (td.children.length!==1||td.firstElementChild.textContent!==text))return false;
      const family=td.children.length?td.firstElementChild.style.fontFamily:'WReaderSans';
      if(!families.includes(family)||w<12||!Number.isFinite(size)||/[\u0590-\u08ff]/.test(text))return false;
      const face=family==='WReaderSans'?style:'normal';
      doc.setFont(family,face);doc.setFontSize(size);
      const lines=text?text.replace(/\r\n?/g,'\n').split('\n').flatMap(line=>
       line?doc.splitTextToSize(line,(w-10)/doc.internal.scaleFactor):['']):[];
      if(lines.join('').replace(/\s/g,'')!==text.replace(/\s/g,'')||
         lines.some(line=>doc.getTextWidth(line)*doc.internal.scaleFactor>w-7))return false;
      h=Math.max(h,lines.length*size*1.35+8);
      const align=css.textAlign==='center'?'center':css.textAlign==='right'?'right':'left';
      cells.push({x,w,end:i,start:i-td.colSpan,align,lines,size,family,face,color:rgb(css.color),
       bg:css.backgroundColor.startsWith('rgba(')?null:rgb(css.backgroundColor)});
      x+=w;
     }
     if(i!==col.length)return false;
     rows.push({cells,h});height+=h;
    }
    const pw=areaW,ph=areaH;
    const scale=tile?Math.min(mm,layout.scale==='Rows'?ph/(height+2):Infinity):
     Math.min(pw/Math.max(sheetWidth,data.width),data.fitSheetToPage?ph/(height+2):Infinity);
    if(!rows.length||pw/scale>8192||rows.some(r=>r.h*scale>ph))return false;
    // In actual-size or fit-rows mode wider sheets continue on the right.
    // Only cut between columns that no merged cell crosses.
    const blocked=new Set();
    for(const row of rows)for(const cell of row.cells)
     for(let j=cell.start+1;j<cell.end;j++)blocked.add(j);
    let start=0,origin=0;
    while(start<col.length){
     let end=start,w=0;
     while(end<col.length && (w+col[end])*scale<=pw+.001)w+=col[end++];
     while(end>start && blocked.has(end))end--;
     if(end===start)return false;
     ends.push(end);start=end;
    }
    start=0;
    for(const end of ends){
    if(start)doc.addPage();
    doc.setLineWidth(.55*scale);doc.setDrawColor(166,178,195);
    let y=mt;
    for(const row of rows){
     const h=row.h*scale;
     if(y+h>ph+mt){doc.addPage();y=mt;}
     for(const c of row.cells){
      if(c.start<start||c.start>=end)continue;
      const x=ml+(c.x-origin)*scale,w=c.w*scale;
      if(c.bg)doc.setFillColor(...c.bg);
      doc.rect(x,y,w,h,c.bg?'FD':'S');
      if(!c.lines.length)continue;
      doc.setFont(c.family,c.face);doc.setFontSize(c.size*scale*doc.internal.scaleFactor);
      doc.setTextColor(...c.color);
      const tx=x+(c.align==='center'?w/2:c.align==='right'?w-5*scale:5*scale);
      const step=c.size*scale*1.35;
      let ty=y+(h-step*c.lines.length)/2+c.size*scale;
      for(const line of c.lines){if(line)doc.text(line,tx,ty,{align:c.align});ty+=step;}
     }
     y+=h;
    }
    origin+=col.slice(start,end).reduce((x,y)=>x+y,0);
    start=end;
    }
    return true;
   }
   if(!paintGrid()){
    if(tile && width>data.width) throw Error('This sheet has wide merged cells or complex formatting. Choose Fit columns or Fit to one page.');
    if(layout?.scale==='Rows'){
     fitWidth=Math.max(fitWidth,(sheet.getBoundingClientRect().height+16)*areaW/areaH);
     if(fitWidth>8192)throw Error('Sheet too long to fit all rows. Choose Fit columns.');
     holder.style.width=fitWidth+'px';options.windowWidth=options.html2canvas.windowWidth=fitWidth;
    }
    doc.setFont('WReaderSans','normal');doc.setFontSize(16);
    if(savedColumns.length)savedColumns.forEach(n=>template.appendChild(n.cloneNode(true)));
    else {
     const columns=Array.from(sheet.rows).find(r=>r.getBoundingClientRect().height>0&&Array.from(r.cells).every(c=>c.colSpan===1));
     if(columns){const cg=document.createElement('colgroup');for(const cell of columns.cells){const col=document.createElement('col');col.style.width=cell.offsetWidth+'px';cg.appendChild(col);}template.appendChild(cg);}
    }
    // Retain worksheet headers on every page; the paginated body excludes THEAD.
    if(sheet.tHead)template.appendChild(sheet.tHead.cloneNode(true));
    const pagePixels=(areaH)*fitWidth/(areaW);
    const maximum=pagePixels-16;
    holder.replaceChildren();let box=null,table=null,body=null;const pages=[];
    function page(){box=document.createElement('div');box.className='wreader-pdf-page';box.style.width=fitWidth+'px';table=template.cloneNode(true);body=document.createElement('tbody');table.appendChild(body);box.appendChild(table);holder.appendChild(box);pages.push(box);}
    page();
    for(const group of groups){
     const nodes=group.map(r=>r.cloneNode(true));nodes.forEach(n=>body.appendChild(n));
     if(box.getBoundingClientRect().height>maximum){
      nodes.forEach(n=>n.remove());if(!body.rows.length)throw Error('A table row is too tall for one PDF page. Use Print and choose Save as PDF.');
      page();nodes.forEach(n=>body.appendChild(n));
      if(box.getBoundingClientRect().height>maximum)throw Error('A merged table row is too tall for one PDF page. Use Print and choose Save as PDF.');
     }
    }
    // One continuous paint preserves jsPDF's page index, fonts and margin transforms.
    // Empty space after each complete group aligns the next table with the next printable page.
    pages.forEach((p,n)=>{if(n<pages.length-1)p.style.height=pagePixels+'px';});
    await doc.html(holder,options);
   }
  }else await doc.html(holder,options);
  if(layout&&layout.scale==='Page'&&doc.getNumberOfPages()!==1)
   throw Error('The content cannot fit on a single page. Choose a larger paper size or Fit width.');
  if(hasEmoji){
   // Restore the original scalar as a UTF-16BE pair before writing ToUnicode.
   // PDFBox still checks the full, unmodified input against extracted text.
   const unicode=metadata[emojiIndex].toUnicode;
   for(const gid of Object.keys(unicode)){
    const alias=unicode[gid];
    if(alias>=0xE000 && alias<0xEB00){
     const pair=String.fromCodePoint(alias-0xE000+0x1F000);
     unicode[gid]=pair.charCodeAt(0)*65536+pair.charCodeAt(1);
    }
   }
  }
  const bytes=new Uint8Array(doc.output('arraybuffer'));
  if(bytes.length>64*1024*1024)throw Error('The PDF exceeds the 64 MB export limit.');
  window.wReaderPdf={state:'done',bands:ends.length>1?ends:[],bytes:bytes,size:bytes.length,pages:doc.getNumberOfPages()};
 }catch(e){window.wReaderPdf={state:'error',error:String(e&&e.message||e)}}
})();
window.wReaderPdfChunk=function(offset,length){
 const b=window.wReaderPdf.bytes;if(!b)throw Error('PDF is not ready');
 return btoa(String.fromCharCode.apply(null,b.subarray(offset,offset+length)));
};
