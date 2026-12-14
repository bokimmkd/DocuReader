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
  const doc=new window.jspdf.jsPDF({orientation:data.landscape?'landscape':'portrait',unit:'mm',format:'a4',compress:true,putOnlyUsedFonts:true});
  const fonts=[['NotoSans-Regular','WReaderSans','normal'],['NotoSans-Bold','WReaderSans','bold'],['NotoSans-Italic','WReaderSans','italic'],['NotoSans-BoldItalic','WReaderSans','bolditalic'],['NotoSansMath-Regular','WReaderMath','normal'],['NotoSansSymbols-Regular','WReaderSymbols','normal'],['NotoSansSymbols2-Regular','WReaderSymbols2','normal']];
  for(const [file,family,style]of fonts){
   const bytes=new Uint8Array(await(await fetch('fonts/'+file+'.ttf')).arrayBuffer());
   let binary='';for(let i=0;i<bytes.length;i+=16384)binary+=String.fromCharCode.apply(null,bytes.subarray(i,i+16384));
   doc.addFileToVFS(file+'.ttf',binary);doc.addFont(file+'.ttf',family,style);
  }
  const families=['WReaderSans','WReaderMath','WReaderSymbols','WReaderSymbols2'];
  const metadata=families.map(f=>doc.getFont(f,'normal').metadata);
  const walker=document.createTreeWalker(holder,NodeFilter.SHOW_TEXT);const nodes=[];
  while(walker.nextNode()){if(!walker.currentNode.parentElement.closest('style,script'))nodes.push(walker.currentNode);if(nodes.length>50000)throw Error('This document has too much text to export.');}
  for(const node of nodes){
   const groups=[];let family=0,run='';
   for(const ch of node.nodeValue){
    const cp=ch.codePointAt(0);let selected=0;
    if(cp>=32&&!(cp>=0x200b&&cp<=0x200f)&&!(cp>=0xfe00&&cp<=0xfe0f)){
     selected=cp>65535?-1:metadata.findIndex(m=>m.characterToGlyph(cp)>0);
     if(selected<0)throw Error('Some characters need a different PDF font. Use Print and choose Save as PDF for this document.');
    }
    if(selected!==family&&run){groups.push([family,run]);run='';}family=selected;run+=ch;
   }
   if(run)groups.push([family,run]);
   if(groups.some(g=>g[0]!==0)){
    const fragment=document.createDocumentFragment();for(const [f,text]of groups){const span=document.createElement('span');span.style.setProperty('font-family',families[f],'important');if(f){span.style.fontWeight='normal';span.style.fontStyle='normal';}span.textContent=text;fragment.appendChild(span);}node.replaceWith(fragment);
   }
  }
  await document.fonts.ready;
  doc.setFont('WReaderSans','normal');
  const options={x:0,y:0,width:doc.internal.pageSize.getWidth()-20,windowWidth:data.width,
   margin:[10,10,10,10],autoPaging:'text',fontFaces:[],
   html2canvas:{backgroundColor:'#ffffff',logging:false,useCORS:false,allowTaint:false,windowWidth:data.width}};
  const tables=holder.querySelectorAll('table');
  const sheet=holder.querySelector('table.sheet')||(tables.length===1&&holder.textContent.trim()===tables[0].textContent.trim()?tables[0]:null);
  if(sheet){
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
    fitWidth=Math.max(fitWidth,(height+16)*(doc.internal.pageSize.getWidth()-20)/(doc.internal.pageSize.getHeight()-20));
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
       savedColumns.length!==1||savedColumns[0].children.length<20||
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
      cells.push({x,w,align,lines,size,family,face,color:rgb(css.color),
       bg:css.backgroundColor.startsWith('rgba(')?null:rgb(css.backgroundColor)});
      x+=w;
     }
     if(i!==col.length)return false;
     rows.push({cells,h});height+=h;
    }
    const pw=doc.internal.pageSize.getWidth()-20,ph=doc.internal.pageSize.getHeight()-20;
    const scale=Math.min(pw/Math.max(sheetWidth,data.width),data.fitSheetToPage?ph/(height+2):Infinity);
    if(!rows.length||pw/scale>8192||rows.some(r=>r.h*scale>ph))return false;
    doc.setLineWidth(.55*scale);doc.setDrawColor(166,178,195);
    let y=10;
    for(const row of rows){
     const h=row.h*scale;
     if(y+h>ph+10){doc.addPage();y=10;}
     for(const c of row.cells){
      const x=10+c.x*scale,w=c.w*scale;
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
    return true;
   }
   if(!paintGrid()){
    doc.setFont('WReaderSans','normal');doc.setFontSize(16);
    if(savedColumns.length)savedColumns.forEach(n=>template.appendChild(n.cloneNode(true)));
    else {
     const columns=Array.from(sheet.rows).find(r=>r.getBoundingClientRect().height>0&&Array.from(r.cells).every(c=>c.colSpan===1));
     if(columns){const cg=document.createElement('colgroup');for(const cell of columns.cells){const col=document.createElement('col');col.style.width=cell.offsetWidth+'px';cg.appendChild(col);}template.appendChild(cg);}
    }
    // Retain worksheet headers on every page; the paginated body excludes THEAD.
    if(sheet.tHead)template.appendChild(sheet.tHead.cloneNode(true));
    const pagePixels=(doc.internal.pageSize.getHeight()-20)*fitWidth/(doc.internal.pageSize.getWidth()-20);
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
  const bytes=new Uint8Array(doc.output('arraybuffer'));
  if(bytes.length>64*1024*1024)throw Error('The PDF exceeds the 64 MB export limit.');
  window.wReaderPdf={state:'done',bytes:bytes,size:bytes.length,pages:doc.getNumberOfPages()};
 }catch(e){window.wReaderPdf={state:'error',error:String(e&&e.message||e)}}
})();
window.wReaderPdfChunk=function(offset,length){
 const b=window.wReaderPdf.bytes;if(!b)throw Error('PDF is not ready');
 return btoa(String.fromCharCode.apply(null,b.subarray(offset,offset+length)));
};
