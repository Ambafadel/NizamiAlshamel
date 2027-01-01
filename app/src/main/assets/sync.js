/* المزامنة مع Supabase: تعمل دون اتصال، وترسل التغييرات عند توفره. عند التعارض تُعتمد نسخة الخادم ويُسجَّل ذلك. */
const SKEY='nizam-sync';
let S;try{S=JSON.parse(localStorage.getItem(SKEY))}catch(e){}
S=S||{url:'',anon:'',email:'',token:'',refresh:'',last:0,base:{},dev:String(10+Math.floor(Math.random()*90)),status:''};
const saveS=()=>{try{localStorage.setItem(SKEY,JSON.stringify(S))}catch(e){toast('ذاكرة المزامنة ممتلئة')}};
const COLS=['rec','pak','out','open'];
const hash=v=>{const t=JSON.stringify(v,(k,x)=>x&&typeof x==='object'&&!Array.isArray(x)?Object.fromEntries(Object.keys(x).sort().map(k=>[k,x[k]])):x);
 let h=5381;for(let i=0;i<t.length;i++)h=(h*33^t.charCodeAt(i))>>>0;return h+':'+t.length};
function local(){const m=new Map();COLS.forEach(c=>db[c].forEach(x=>m.set(c+'/'+x.id,x)));m.set('meta/co',db.co);m.set('meta/lists',db.lists);return m}

async function call(path,body,retry=true){
 const r=await fetch(S.url+path,{method:body?'POST':'GET',headers:{apikey:S.anon,'Content-Type':'application/json',...(S.token?{Authorization:'Bearer '+S.token}:{})},body:body&&JSON.stringify(body)});
 if(r.status===401&&retry&&S.refresh){await session('refresh_token',{refresh_token:S.refresh});return call(path,body,false)}
 if(!r.ok)throw new Error('خطأ '+r.status);return r.json()}
async function session(grant,body){const t=S.token;S.token='';
 try{const d=await call('/auth/v1/token?grant_type='+grant,body,false);S.token=d.access_token;S.refresh=d.refresh_token;saveS()}catch(e){S.token=t;throw e}}

/* تطبيق سطر قادم من الخادم */
function apply(row,map){const k=row.col+'/'+row.id,mine=map.get(k),b=S.base[k];
 if(b&&b.rev>=row.rev)return;
 const theirs=row.deleted?null:row.data;
 if(theirs&&!(row.col==='meta'?(row.id==='co'?typeof theirs.name==='string':row.id==='lists'&&Object.keys(NAMES).every(n=>Array.isArray(theirs[n]))):COLS.includes(row.col)&&theirs.id===row.id&&okRec(row.col,theirs)))return;
 const pending=b?(mine?hash(mine):'')!==b.h:false;
 if(pending&&hash(theirs)!==hash(mine??null))log('⚠️ تعارض: اعتُمدت نسخة الخادم. نسختك: '+(mine?JSON.stringify(mine).slice(0,300):'محذوف'));
 if(row.col==='meta'){if(theirs)db[row.id]=theirs}
 else{const a=db[row.col],i=a.findIndex(x=>x.id===row.id);
  if(!theirs){if(i>=0)a.splice(i,1)}else{if(i>=0)a[i]=theirs;else a.push(theirs);
   const m=/^([RPO])-(\d+)/.exec(theirs.no||'');if(m)db.seq[m[1]]=Math.max(db.seq[m[1]],+m[2])}}
 S.base[k]={rev:row.rev,h:theirs?hash(theirs):''}}

async function pull(){let n=0;for(;;){const rows=await call(`/rest/v1/records?select=id,col,data,deleted,rev&rev=gt.${S.last}&order=rev.asc&limit=500`);
 if(!rows.length)return n;const map=local();rows.forEach(r=>apply(r,map));S.last=rows[rows.length-1].rev;n+=rows.length;IDX=null}}
function pending(){const m=local(),out=[];
 for(const[k,v]of m){const b=S.base[k],h=hash(v);if(!b||b.h!==h){const[col,id]=k.split('/');out.push({col,id,data:JSON.parse(JSON.stringify(v)),deleted:false,base:b?b.rev:0,h})}}
 for(const[k,b]of Object.entries(S.base))if(b.h&&!m.has(k)){const[col,id]=k.split('/');out.push({col,id,data:null,deleted:true,base:b.rev,h:''})}
 return out}
async function push(){const all=pending();for(let i=0;i<all.length;i+=300){const part=all.slice(i,i+300);
 const res=await call('/rest/v1/rpc/push_records',{items:part.map(({h,...x})=>x)});
 const map=local();
 for(const r of res){const k=r.col+'/'+r.id,sent=part.find(x=>x.col===r.col&&x.id===r.id);
  if(r.ok)S.base[k]={rev:r.rev,h:sent.h};
  else if(r.denied){log('⛔ رفض الخادم تغييراً لا تسمح به صلاحيتك: '+k);delete S.base[k];map.delete(k);
    if(r.rev)apply(r,map);else if(r.col!=='meta')db[r.col]=db[r.col].filter(v=>v.id!==r.id)}
  else{if(!S.base[k])S.base[k]={rev:0,h:sent.base?sent.h:''};apply(r,map)}}
 IDX=null}}

let busy=false,timer;
function later(){if(!S.token)return;clearTimeout(timer);timer=setTimeout(sync,1500)}
async function sync(){if(!S.token||busy)return;busy=true;
 try{S.role=await call('/rest/v1/rpc/my_role',{});await pull();await push();await pull();S.status='آخر مزامنة '+new Date().toLocaleTimeString('en-GB')}
 catch(e){S.status='تعذّرت المزامنة: '+e.message}
 finally{busy=false;IDX=null;save();saveS();
  /* لا نعيد رسم الشاشة أثناء الإدخال */
  if(!ed&&!['INPUT','SELECT','TEXTAREA'].includes(document.activeElement?.tagName)&&(tab==='home'||tab==='set'))render()}}
async function login(){const v=i=>$(i).value.trim();const url=v('su').replace(/\/+$/,''),anon=v('sk'),email=v('se'),password=$('sp').value;
 if(!/^https:\/\/.+/.test(url)||!anon||!email||!password)return toast('أكمل حقول المزامنة (الرابط يبدأ بـ https)');
 if(url!==S.url||email!==S.email){S.base={};S.last=0}
 Object.assign(S,{url,anon,email,token:'',refresh:'',role:''});
 try{await session('password',{email,password})}catch(e){return toast('فشل تسجيل الدخول: '+e.message)}
 saveS();document.activeElement.blur();toast('جارٍ المزامنة…');await sync();render();toast(S.status)}
function logout(){const n=pending().length;if(!confirm(n?`توجد ${n} تغييرات لم ترسل. تسجيل الخروج؟`:'تسجيل الخروج من المزامنة؟'))return;S.token=S.refresh='';S.base={};S.last=0;S.status='';saveS();render()}
const syncCard=()=>`<div class="card"><h2>المزامنة السحابية</h2>${S.token?`<div class="k">${esc(S.email)}<br>${esc(S.status)} · بانتظار الإرسال: ${pending().length}</div><button class="full" onclick="sync().then(()=>toast(S.status))">مزامنة الآن</button><button class="full alt" onclick="logout()">تسجيل الخروج</button>`:
 `${[['su','رابط المشروع','url',S.url],['sk','المفتاح العام (anon)','text',S.anon],['se','البريد','email',S.email],['sp','كلمة المرور','password','']].map(([i,l,t,v])=>`<label>${l}</label><input id="${i}" type="${t}" value="${esc(v)}" dir="ltr">`).join('')}<button class="full" onclick="login()">دخول ومزامنة</button>`}</div>`;
addEventListener('online',()=>sync());setInterval(()=>sync(),20000);
