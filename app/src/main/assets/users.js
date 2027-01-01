/* المستخدمون والصلاحيات. مع المزامنة: الدور من الخادم. بدونها: مستخدمون برمز سري على هذا الهاتف. */
const ROLES={manager:'المدير',store:'أمين المخزن',accountant:'المحاسب'};
const RIGHTS={store:['rec','pak'],accountant:['out']};
let users=[],me=null,hiddenAt=0;
try{users=JSON.parse(localStorage.getItem('nizam-users'))||[]}catch(e){}
const role=()=>S.token?(S.role||'store'):users.length?(me?me.role:'none'):'manager';
const can=a=>role()==='manager'||(RIGHTS[role()]||[]).includes(a);
const deny=a=>can(a)?false:(toast('ليست لديك صلاحية لهذا الإجراء'),true);
const actor=()=>(S.token?S.email:me?me.name:'المدير')+(window.Android&&Android.device?' · '+Android.device():'');
async function pinHash(salt,pin){let d=new TextEncoder().encode(salt+':'+pin);for(let i=0;i<2000;i++)d=new Uint8Array(await crypto.subtle.digest('SHA-256',d));return Array.from(d,b=>b.toString(16).padStart(2,'0')).join('')}
const saveUsers=()=>localStorage.setItem('nizam-users',JSON.stringify(users));
/* شاشة الدخول */
function gate(){if(S.token||!users.length||me)return false;
 head();$('nav').innerHTML='';$('main').className='enter';
 $('main').innerHTML=`<div class="card"><h2>تسجيل الدخول</h2><label>المستخدم</label><select id="lu">${users.map((u,i)=>`<option value="${i}">${esc(u.name)}</option>`).join('')}</select><label>الرمز السري</label><input id="lp" type="password" inputmode="numeric"><button class="full" onclick="signIn()">دخول</button></div>`;return true}
let tries=0,until=0;
async function signIn(){if(Date.now()<until)return toast('محاولات كثيرة، انتظر نصف دقيقة');const u=users[+$('lu').value];
 if(await pinHash(u.salt,$('lp').value)!==u.hash){if(++tries>=5){until=Date.now()+30000;tries=0}return toast('الرمز غير صحيح')}
 tries=0;me=u;go('home')}
async function addUser(){if(deny('all'))return;const name=$('un').value.trim(),r=users.length?$('ur').value:'manager',pin=$('upin').value;
 if(!name||!/^\d{4,}$/.test(pin))return toast('أدخل اسماً ورمزاً من 4 أرقام على الأقل');
 if(users.some(u=>u.name===name))return toast('الاسم مكرر');
 const salt=String(crypto.getRandomValues(new Uint32Array(1))[0]),u={name,role:r,salt,hash:await pinHash(salt,pin)};
 users.push(u);saveUsers();if(!me)me=u;commit(`إضافة مستخدم ${name} (${ROLES[r]})`)}
function delUser(i){if(deny('all'))return;const u=users[i];
 if(u.role==='manager'&&users.filter(x=>x.role==='manager').length===1&&users.length>1)return toast('احذف بقية المستخدمين أولاً، فهذا آخر مدير');
 if(!confirm('حذف المستخدم '+u.name+'؟'))return;users.splice(i,1);saveUsers();if(u===me)me=null;commit('حذف مستخدم '+u.name)}
function signOut(){me=null;ed=null;formOpen=false;render(true)}
function userCard(){if(S.token)return `<div class="card"><h2>صلاحيتك</h2><div>${ROLES[role()]}</div><div class="k">تُحدَّد الأدوار من قاعدة البيانات</div></div>`;
 return `<div class="card"><h2>المستخدمون والصلاحيات</h2>${me?`<div class="row"><span>${esc(me.name)} · ${ROLES[me.role]}</span><button class="alt" onclick="signOut()">خروج</button></div>`:'<div class="k">أضف المدير أولاً، وعندها يُطلب الرمز عند فتح التطبيق. احفظ رمز المدير جيداً.</div>'}
 ${can('all')?users.map((u,i)=>`<div class="row" style="margin-top:8px"><span class="k">${esc(u.name)} · ${ROLES[u.role]}</span><button class="del" onclick="delUser(${i})">حذف</button></div>`).join('')+`<label>الاسم</label><input id="un"><label>الدور</label><select id="ur" ${users.length?'':'disabled'}>${Object.entries(ROLES).map(([k,v])=>`<option value="${k}">${v}</option>`).join('')}</select><label>الرمز السري (أرقام)</label><input id="upin" type="password" inputmode="numeric"><button class="full" onclick="addUser()">إضافة مستخدم</button>`:''}</div>`}
document.addEventListener('visibilitychange',()=>{if(document.hidden)hiddenAt=Date.now();else if(me&&hiddenAt&&Date.now()-hiddenAt>60000)signOut()});
