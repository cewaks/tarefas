(function(){
const cfg=window.TAREFAS_CFG||{};
if(!cfg.url||!cfg.key||!window.supabase)return; // sem configuração: o app funciona só neste aparelho
const sb=window.supabase.createClient(cfg.url,cfg.key);
const cj=o=>JSON.stringify(o,(k,v)=>v&&typeof v==='object'&&!Array.isArray(v)?Object.keys(v).sort().reduce((a,x)=>(a[x]=v[x],a),{}):v);
const E=s=>document.querySelector(s),now=()=>new Date().toISOString();
let uid=null,hh=null,mem=null,email='',ready=false,busy=false,again=false,tm=null,subs=null,snap={};
try{snap=JSON.parse(localStorage.getItem('tf1snap'))||{}}catch(e){}
const ssnap=()=>{try{localStorage.setItem('tf1snap',JSON.stringify(snap))}catch(e){}};
function ov(h){let d=E('#sy');if(!d){d=document.createElement('div');d.id='sy';d.style.cssText='position:fixed;inset:0;z-index:60;background:var(--bg);color:var(--tx);overflow:auto;padding:calc(24px + env(safe-area-inset-top,0px)) 20px 24px';document.body.appendChild(d)}d.innerHTML='<div style="max-width:420px;margin:0 auto">'+h+'</div>'}
const ovx=()=>{const d=E('#sy');if(d)d.remove()},msg=m=>{const e=E('#sm');if(e)e.textContent=m};
const tr=m=>/Anonymous sign-ins/i.test(m)?'Preencha o e-mail e a senha.':/Invalid login/i.test(m)?'E-mail ou senha incorretos.':/already registered/i.test(m)?'Este e-mail já tem conta. Toque em Entrar.':/at least 6/i.test(m)?'A senha precisa de 6 caracteres ou mais.':m;
function login(m){ov(`<h2>✅ Tarefas</h2><p class="mu">Entre para sincronizar com sua esposa.</p><label>E-mail<input id="se" type="email" autocomplete="email"></label><label>Senha (mín. 6)<input id="sp" type="password" autocomplete="current-password"></label><button class="b" onclick="SYNC.si()">Entrar</button><button class="b g" onclick="SYNC.su()">Criar conta</button><p class="mu" id="sm">${m||''}</p>`)}
function onb(m){ov(`<h2>Quase lá</h2><label>Seu nome<input id="sn" placeholder="Ex.: Rafael"></label><button class="b" onclick="SYNC.cr()">Criar nossa casa</button><p class="mu">Ou, se seu parceiro(a) já criou a casa, digite o código dela:</p><label>Código<input id="sc" autocapitalize="none"></label><button class="b g" onclick="SYNC.jn()">Entrar com código</button><button class="b g" onclick="SYNC.out()">Sair</button><p class="mu" id="sm">${m||''}</p>`)}
async function si(){const em=E('#se').value.trim(),pw=E('#sp').value;if(!em||!pw)return msg('Preencha o e-mail e a senha.');const{error}=await sb.auth.signInWithPassword({email:em,password:pw});if(error)return msg(tr(error.message));boot()}
async function su(){const em=E('#se').value.trim(),pw=E('#sp').value;if(!em||!pw)return msg('Preencha o e-mail e a senha.');const{data,error}=await sb.auth.signUp({email:em,password:pw});if(error)return msg(tr(error.message));if(!data.session)return msg('Conta criada. Confirme pelo e-mail e depois toque em Entrar (ou desligue "Confirm email" no Supabase).');boot()}
async function cr(){const n=E('#sn').value.trim();if(!n)return msg('Digite seu nome');const{error}=await sb.rpc('create_household',{nick:n});if(error)return msg(error.message);boot()}
async function jn(){const n=E('#sn').value.trim(),c=E('#sc').value.trim();if(!n||!c)return msg('Digite seu nome e o código');const{error}=await sb.rpc('join_household',{invite:c,nick:n});if(error)return msg(error.message);S.tasks=[];S.rot=[];S.notes=[];snap={};ssnap();boot()}
async function out(){if(ready){await push();const n=pend();if(n&&!confirm((n>1?n+' mudanças ainda não foram enviadas e serão perdidas':'1 mudança ainda não foi enviada e será perdida')+' se você sair agora. Sair mesmo assim?'))return}clearTimeout(rt);fail=false;try{await sb.auth.signOut()}catch(e){}ready=false;if(subs){sb.removeChannel(subs);subs=null}S.tasks=[];S.rot=[];S.notes=[];S.sy=0;S.me='eu';snap={};ssnap();try{localStorage.removeItem('tf1mem')}catch(e){}mark();save();cl();render();login()}
function cache(){try{return JSON.parse(localStorage.getItem('tf1mem'))}catch(e){return null}}
async function boot(){const{data:{session}}=await sb.auth.getSession();if(!session){login();return}uid=session.user.id;email=session.user.email;
const r=await sb.from('members').select('*').eq('user_id',uid).maybeSingle();
if(r.error){const c=cache();if(c){mem=c.mem;hh=mem.household;Object.assign(WHO,c.who);ovx();start()}return}
if(!r.data){onb();return}mem=r.data;hh=mem.household;
const n=await sb.from('members').select('slot,name');(n.data||[]).forEach(x=>{if(x.name)WHO[x.slot]=x.name});
try{localStorage.setItem('tf1mem',JSON.stringify({mem,who:{eu:WHO.eu,ela:WHO.ela}}))}catch(e){}
ovx();start()}
// Junta três versões do mesmo item: b = última sincronizada, l = deste aparelho, r = do banco.
// Campo mudado só de um lado fica com esse lado; mudado nos dois: listas se somam, contagens ficam com a maior, textos longos se juntam e o resto fica com o deste aparelho.
// Contagem não soma porque o envio pode ter chegado sem a resposta voltar: somar contaria a mesma vez em dobro.
const isO=v=>!!v&&typeof v==='object'&&!Array.isArray(v),cp=v=>v===undefined?v:JSON.parse(JSON.stringify(v));
function minus(a,b){const n={};b.forEach(x=>{const c=cj(x);n[c]=(n[c]||0)+1});return a.filter(x=>{const c=cj(x);if(n[c]){n[c]--;return false}return true})}
function mlist(b,l,r){const o=minus(r,minus(b,l)).concat(minus(minus(l,b),minus(r,b)));return o.every(x=>typeof x==='string')?[...new Set(o)].sort():o}
function msubs(b,l,r){const f=(a,t)=>a.find(x=>x.t===t),o=[];l.forEach(x=>{const y=f(b,x.t),z=f(r,x.t);if(z)o.push(y&&cj(x)===cj(y)?z:x);else if(!y||cj(x)!==cj(y))o.push(x)});r.forEach(z=>{if(!f(l,z.t)&&!f(b,z.t))o.push(z)});return o}
function mcnt(b,l,r){const o={};new Set([...Object.keys(l),...Object.keys(r)]).forEach(d=>{const B=+b[d]||0,L=+l[d]||0,R=+r[d]||0;o[d]=L===B?R:R===B?L:Math.max(L,R)});return o}
function m3(b,l,r){const o={};new Set([...Object.keys(r),...Object.keys(l)]).forEach(k=>{const B=b[k],L=l[k],R=r[k];let v;
if(cj(L)===cj(R)||cj(L)===cj(B))v=R;else if(cj(R)===cj(B))v=L;
else if(k==='subs'&&Array.isArray(L)&&Array.isArray(R))v=msubs(B||[],L,R);
else if(k==='log'&&Array.isArray(L)&&Array.isArray(R))v=mlist(B||[],L,R);
else if(k==='cnt'&&isO(L)&&isO(R))v=mcnt(B||{},L,R);
else if(k==='up')v=String(L)>String(R)?L:R;
else if((k==='nt'||k==='x')&&L&&R)v=L.includes(R)?L:R.includes(L)?R:R+'\n'+L;
else v=L;
if(v!==undefined)o[k]=cp(v)});
const n=+o.n||1;if(n>1&&isO(o.cnt)&&Array.isArray(o.log))Object.keys(o.cnt).forEach(d=>{if(o.cnt[d]>=n){o.cnt[d]=n;if(!o.log.includes(d))o.log.push(d)}});
return o}
// Troca o conteúdo sem trocar o objeto: um formulário aberto continua apontando para o item certo
function setO(o,v){Object.keys(o).forEach(k=>{if(!(k in v))delete o[k]});Object.assign(o,v)}
const lst=kind=>kind==='task'?S.tasks:kind==='note'?(S.notes=S.notes||[]):S.rot;
function ap(row){const k=row.kind+':'+row.id,arr=lst(row.kind),i=arr.findIndex(x=>x.id===row.id),b=snap[k],dirty=i>=0&&cj(arr[i])!==b;
if(row.deleted){if(dirty)return; // excluído em outro lugar, mas mudado aqui: a mudança fica e volta para o banco
if(i>=0)arr.splice(i,1);delete snap[k];return}
if(i<0&&b!==undefined)return; // excluído aqui e ainda não enviado
const d=cp(row.data);d.id=row.id;
if(i<0)arr.push(d);else if(!dirty)setO(arr[i],d);else if(b!==undefined)setO(arr[i],m3(JSON.parse(b),arr[i],d));
snap[k]=cj(d)}
function curr(){const c={};S.tasks.forEach(t=>c['task:'+t.id]=t);S.rot.forEach(r=>c['rot:'+r.id]=r);(S.notes||[]).forEach(n=>c['note:'+n.id]=n);return c}
// Quantas mudanças deste aparelho ainda não chegaram ao banco
function pend(){const c=curr();return Object.keys(c).filter(k=>cj(c[k])!==snap[k]).length+Object.keys(snap).filter(k=>!c[k]).length}
let fail=false,rt=null;
function mark(){let e=E('#syb');const n=ready&&(fail||navigator.onLine===false)?pend():0;if(!n){if(e)e.remove();return}
if(!e){const m=E('#me');if(!m)return;e=document.createElement('button');e.id='syb';e.title='Mudanças que ainda não foram enviadas. Toque para tentar agora.';e.onclick=()=>SYNC.sync();m.parentNode.insertBefore(e,m)}
e.textContent='⚠️ '+n+' por enviar'}
async function pull(){const all=[];
for(let f=0;;f+=1000){const r=await sb.from('items').select('*').eq('household',hh).order('id').range(f,f+999);if(r.error)return false;all.push(...r.data);if(r.data.length<1000)break}
all.forEach(ap);if(window.afterPull)window.afterPull();ssnap();render();return true}
const split=k=>{const p=k.indexOf(':');return[k.slice(0,p),k.slice(p+1)]};
// Envia o que mudou. Antes de gravar, lê a versão do banco e junta; só grava se ninguém mudou no meio do caminho.
async function pushOnce(){let ok=true,miss=false,merged=false;const c0=curr(),ks=Object.keys(c0).filter(k=>cj(c0[k])!==snap[k]),rows={};
for(let i=0;i<ks.length;i+=100){const r=await sb.from('items').select('*').eq('household',hh).in('id',ks.slice(i,i+100).map(k=>split(k)[1]));if(r.error)return{ok:false};r.data.forEach(x=>rows[x.kind+':'+x.id]=x)}
const ins=[];
for(const k of ks){const row=rows[k],[kind,id]=split(k);
if(row&&!row.deleted){const o=curr()[k];if(!o)continue;const a=cj(o);ap(row);if(cj(o)!==a)merged=true}
const o=curr()[k];if(!o)continue;const c=cj(o),data=JSON.parse(c);
if(!row){ins.push({k,c,row:{household:hh,id,kind,owner:uid,priv:!!o.priv,data}});continue}
if(!row.deleted&&c===snap[k])continue;
const u=await sb.from('items').update({priv:!!o.priv,data,deleted:false,updated_at:now()}).eq('household',hh).eq('id',id).eq('updated_at',row.updated_at).select('id');
if(u.error)ok=false;else if(!u.data.length)miss=true;else snap[k]=c}
for(const kd of ['task','rot','note']){const g=ins.filter(x=>x.row.kind===kd);if(!g.length)continue;const r=await sb.from('items').insert(g.map(x=>x.row));if(r.error)ok=false;else g.forEach(x=>snap[x.k]=x.c)}
const c1=curr();
for(const k of Object.keys(snap)){if(c1[k])continue;const r=await sb.from('items').update({deleted:true,updated_at:now()}).eq('household',hh).eq('id',split(k)[1]);if(r.error)ok=false;else delete snap[k]}
ssnap();if(merged)render();return{ok,miss}}
async function push(){if(!ready)return false;if(busy){again=true;return busy}
busy=(async()=>{let r={ok:false};try{let n=0;do{again=false;r=await pushOnce()}while(r.ok&&(r.miss||again)&&++n<5)}catch(e){r={ok:false}}return r.ok&&!r.miss})();
const ok=await busy;busy=false;fail=!ok;clearTimeout(rt);if(fail)rt=setTimeout(push,30000);mark();return ok}
function subscribe(){if(subs)sb.removeChannel(subs);subs=sb.channel('items-'+hh).on('postgres_changes',{event:'*',schema:'public',table:'items',filter:'household=eq.'+hh},p=>{if(p.new&&p.new.id){ap(p.new);ssnap();render()}}).subscribe()}
async function start(){S.me=mem.slot;S.sy=1;window.meLabel=()=>'👤 '+(WHO[S.me]||'Eu');E('#me').onclick=account;await pull();ready=true;await push();subscribe();render()}
async function account(){const r=await sb.from('households').select('code').maybeSingle();modal(`<h3>👤 ${esc(WHO[S.me])}</h3><p class="mu">${esc(email)}</p><p>Código da casa: <b>${r.data?esc(r.data.code):'—'}</b></p><p class="mu">Passe este código para sua esposa criar a conta dela e escolher "Entrar com código".</p><button class="b g" onclick="SYNC.sync()">⟳ Sincronizar agora</button>${window.extras?extras():''}<h4>Conta</h4><button class="b d" onclick="SYNC.out()">Sair (apaga os dados deste aparelho)</button>`)}
window.onSave=()=>{if(!ready)return;mark();clearTimeout(tm);tm=setTimeout(push,900)};
addEventListener('offline',mark);
addEventListener('online',()=>{if(ready)push().then(pull)});
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&ready)push().then(pull)});
window.SYNC={si,su,cr,jn,out,sync:async()=>{const a=await push(),b=await pull();mark();toast(a&&b?'Sincronizado':'Não consegui sincronizar. As mudanças estão guardadas neste aparelho.')}};
boot().catch(()=>{});
})();
