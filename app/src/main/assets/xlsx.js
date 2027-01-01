/* ملف xlsx حقيقي (ZIP بدون ضغط) */
const CRC=Array.from({length:256},(_,n)=>{for(let k=0;k<8;k++)n=n&1?0xedb88320^(n>>>1):n>>>1;return n>>>0});
const crc32=b=>{let c=~0;for(const x of b)c=CRC[(c^x)&255]^(c>>>8);return ~c>>>0};
function zip(files){const enc=new TextEncoder(),out=[],dir=[];let off=0;
 const le=(...f)=>{const a=[];for(const[v,n]of f)for(let i=0;i<n;i++)a.push(v>>>(8*i)&255);return new Uint8Array(a)};
 for(const[name,text]of files){const n=enc.encode(name),d=enc.encode(text),meta=[[20,2],[0x800,2],[0,2],[0,2],[33,2],[crc32(d),4],[d.length,4],[d.length,4],[n.length,2],[0,2]];
  const head=le([0x04034b50,4],...meta);out.push(head,n,d);
  dir.push(le([0x02014b50,4],[20,2],...meta,[0,2],[0,2],[0,2],[0,4],[off,4]),n);off+=head.length+n.length+d.length}
 const size=dir.reduce((t,a)=>t+a.length,0),end=le([0x06054b50,4],[0,2],[0,2],[files.length,2],[files.length,2],[size,4],[off,4],[0,2]);
 const all=[...out,...dir,end],res=new Uint8Array(all.reduce((t,a)=>t+a.length,0));let p=0;for(const a of all){res.set(a,p);p+=a.length}return res}
function workbook(rows){const x=v=>String(v).replace(/[\x00-\x08\x0b\x0c\x0e-\x1f]/g,'').replace(/[&<>"]/g,c=>'&#'+c.charCodeAt(0)+';');
 const H='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',O='http://schemas.openxmlformats.org/',R=O+'officeDocument/2006/relationships';
 const sheet=rows.map(r=>'<row>'+r.map(c=>typeof c==='number'?`<c><v>${c}</v></c>`:`<c t="inlineStr"><is><t>${x(c)}</t></is></c>`).join('')+'</row>').join('');
 return zip([['[Content_Types].xml',`${H}<Types xmlns="${O}package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>`],
  ['_rels/.rels',`${H}<Relationships xmlns="${O}package/2006/relationships"><Relationship Id="rId1" Type="${R}/officeDocument" Target="xl/workbook.xml"/></Relationships>`],
  ['xl/workbook.xml',`${H}<workbook xmlns="${O}spreadsheetml/2006/main" xmlns:r="${R}"><sheets><sheet name="الخلاصة" sheetId="1" r:id="rId1"/></sheets></workbook>`],
  ['xl/_rels/workbook.xml.rels',`${H}<Relationships xmlns="${O}package/2006/relationships"><Relationship Id="rId1" Type="${R}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>`],
  ['xl/worksheets/sheet1.xml',`${H}<worksheet xmlns="${O}spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0" rightToLeft="1"/></sheetViews><cols><col min="1" max="1" width="40" customWidth="1"/><col min="2" max="8" width="18" customWidth="1"/></cols><sheetData>${sheet}</sheetData></worksheet>`]])}
function xlsx(){const[h,r]=filtered(),data=workbook([h,...r]),name='summary-'+today()+'.xlsx',type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
 if(window.Android){let b='';for(let i=0;i<data.length;i+=8192)b+=String.fromCharCode(...data.subarray(i,i+8192));return Android.saveBase64(name,btoa(b),type)}
 const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([data],{type}));a.download=name;a.click()}
