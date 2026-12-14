/**
 * Console d'administration : une seule page HTML autonome (pas de CDN, pas de dépendance).
 * Intégrée comme chaîne TypeScript car le build (tsc) ne copie pas les fichiers non-TS.
 * Tout contenu dynamique passe par textContent : jamais d'innerHTML avec des données.
 */
const CSS = String.raw`
:root{--bg:#f6f4ef;--card:#fff;--ink:#1d1b16;--mut:#6b675c;--line:#e3dfd3;--acc:#1f6f4a;--acc2:#e8f3ed;--warn:#b26a00;--bad:#b3261e}
@media(prefers-color-scheme:dark){:root{--bg:#14130f;--card:#1e1c17;--ink:#f1eee6;--mut:#a29d8e;--line:#34312a;--acc:#4cc38a;--acc2:#1c2e25;--warn:#e7a23a;--bad:#ff8a80}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.45 system-ui,sans-serif}
header{display:flex;align-items:center;gap:12px;padding:12px 20px;border-bottom:1px solid var(--line);background:var(--card);position:sticky;top:0;z-index:5}
header b{font-size:17px}header .sp{flex:1}
nav{display:flex;gap:4px;padding:8px 20px;overflow-x:auto;border-bottom:1px solid var(--line);background:var(--card)}
nav button{border:0;background:none;color:var(--mut);padding:8px 14px;border-radius:8px;font:inherit;cursor:pointer;white-space:nowrap}
nav button.on{background:var(--acc2);color:var(--acc);font-weight:600}
main{max-width:1100px;margin:0 auto;padding:20px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:12px}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:16px}
.kpi b{display:block;font-size:26px}.kpi span{color:var(--mut);font-size:13px}
h2{margin:24px 0 10px;font-size:17px}h2:first-child{margin-top:0}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);border-radius:12px;overflow:hidden}
th,td{text-align:left;padding:9px 12px;border-bottom:1px solid var(--line);vertical-align:top;font-size:14px}
th{color:var(--mut);font-weight:600;font-size:12px;text-transform:uppercase;letter-spacing:.04em}
.tw{overflow-x:auto}
button.b,a.b{border:1px solid var(--line);background:var(--card);color:var(--ink);padding:7px 12px;border-radius:8px;font:inherit;cursor:pointer;margin:2px 4px 2px 0}
button.p{background:var(--acc);border-color:var(--acc);color:#fff}button.d{color:var(--bad);border-color:var(--bad)}
input,select,textarea{font:inherit;color:var(--ink);background:var(--bg);border:1px solid var(--line);border-radius:8px;padding:8px 10px;width:100%}
textarea{min-height:80px;resize:vertical}label{display:block;font-size:13px;color:var(--mut);margin:10px 0 4px}
.row{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px}
.tag{display:inline-block;padding:2px 8px;border-radius:99px;font-size:12px;background:var(--acc2);color:var(--acc)}
.tag.w{background:#fff1d6;color:var(--warn)}.tag.x{background:#fde4e1;color:var(--bad)}
.msg{padding:10px 14px;border-radius:10px;margin:0 0 12px;background:var(--acc2);color:var(--acc)}.msg.err{background:#fde4e1;color:var(--bad)}
.login{max-width:340px;margin:12vh auto;padding:0 16px}.chk{display:flex;gap:8px;align-items:center;margin:10px 0}.chk input{width:auto}
.bars{display:flex;align-items:flex-end;gap:4px;height:90px}.bars i{flex:1;background:var(--acc);border-radius:3px 3px 0 0;min-height:2px}
.mut{color:var(--mut);font-size:13px}.hide{display:none}
`;

const JS = String.raw`
const $=(s,r=document)=>r.querySelector(s);
function h(tag,attrs,...kids){const e=document.createElement(tag);for(const[k,v]of Object.entries(attrs||{})){if(k==='class')e.className=v;else if(k.startsWith('on'))e.addEventListener(k.slice(2),v);else if(v===true)e.setAttribute(k,'');else if(v!==false&&v!=null)e.setAttribute(k,v)}for(const c of kids.flat())if(c!=null&&c!==false)e.append(c.nodeType?c:document.createTextNode(String(c)));return e}
async function api(method,path,body){
  const r=await fetch('/admin/api'+path,{method,headers:{'content-type':'application/json','x-garde-admin':'1'},body:body===undefined?undefined:JSON.stringify(body)});
  if(r.status===204)return null;
  let j=null;try{j=await r.json()}catch{}
  if(r.status===401&&path!=='/login'){showLogin();throw new Error('Session expirée.')}
  if(!r.ok)throw new Error((j&&j.message)||'Erreur '+r.status);
  return j;
}
const fmt=d=>d?new Date(d).toLocaleString('fr-FR',{dateStyle:'short',timeStyle:'short'}):'—';
const money=n=>new Intl.NumberFormat('fr-FR').format(n)+' FCFA';
let tab='stats';const root=$('#root');
function flash(text,err){const m=h('div',{class:'msg'+(err?' err':'')},text);const box=$('#flash');box.replaceChildren(m);setTimeout(()=>m.remove(),err?8000:4000)}
async function run(fn){try{return await fn()}catch(e){flash(e.message,true)}}
function showLogin(){
  const u=h('input',{autocomplete:'username',placeholder:'Identifiant'}),p=h('input',{type:'password',autocomplete:'current-password',placeholder:'Mot de passe'});
  const go=async()=>{try{await api('POST','/login',{username:u.value,password:p.value});boot()}catch(e){err.textContent=e.message}};
  const err=h('p',{class:'mut',style:'color:var(--bad)'});
  p.addEventListener('keydown',e=>{if(e.key==='Enter')go()});
  root.replaceChildren(h('div',{class:'login'},h('h1',{},'Garde — Administration'),h('div',{class:'card'},u,h('div',{style:'height:10px'}),p,err,h('div',{style:'height:10px'}),h('button',{class:'b p',onclick:go},'Se connecter'))));
}
const TABS=[['stats','Tableau de bord'],['users','Utilisateurs'],['centers','Centres'],['ann','Annonces'],['settings','Réglages'],['errors','Erreurs'],['push','Notification'],['log','Journal']];
async function boot(){
  let me;try{me=await api('GET','/me')}catch{return showLogin()}
  const nav=h('nav',{},TABS.map(([k,l])=>h('button',{class:k===tab?'on':'',onclick:()=>{tab=k;boot()}},l)));
  const body=h('main',{},h('div',{id:'flash'}),h('div',{id:'view'}));
  root.replaceChildren(h('header',{},h('b',{},'Garde — Administration'),h('span',{class:'sp'}),h('span',{class:'mut'},me.admin),h('button',{class:'b',onclick:async()=>{await api('POST','/logout',{});showLogin()}},'Déconnexion')),nav,body);
  await run(()=>({stats:vStats,users:vUsers,centers:vCenters,ann:vAnn,settings:vSettings,errors:vErrors,push:v=>vPush(me)(v),log:vLog})[tab]($('#view')));
}
async function vStats(v){
  const s=await api('GET','/stats');
  const k=(n,l)=>h('div',{class:'card kpi'},h('b',{},n),h('span',{},l));
  const max=Math.max(1,...s.series.map(x=>x.deposits));
  v.replaceChildren(h('div',{class:'grid'},k(s.users,'Comptes'),k(s.usersNew7,'Nouveaux (7 j)'),k(s.usersActive7,'Actifs (7 j)'),k(s.usersDisabled,'Suspendus'),k(s.centers,'Centres'),k(s.inCustody,'En garde'),k(s.overdue,'En retard'),k(s.deposits24,'Dépôts (24 h)'),k(s.collected24,'Retraits (24 h)'),k(money(s.revenue7),'Encaissé (7 j)'),k(s.sessions,'Sessions ouvertes'),k(s.errors24,'Erreurs (24 h)'),k(s.devices+s.clientDevices,'Appareils notifiables')),
    h('h2',{},'Dépôts par jour (14 derniers jours)'),h('div',{class:'card'},h('div',{class:'bars'},s.series.map(x=>h('i',{title:x.day+' : '+x.deposits,style:'height:'+Math.round(x.deposits/max*100)+'%'}))),h('p',{class:'mut'},'Notifications à distance : ',s.pushEnabled?'activées':'non configurées (Firebase)')));
}
async function vUsers(v){
  const q=h('input',{placeholder:'Rechercher (nom ou téléphone)'});
  const list=h('div',{});
  const load=async()=>{const r=await api('GET','/users?q='+encodeURIComponent(q.value));
    list.replaceChildren(h('div',{class:'tw'},h('table',{},h('tr',{},['Nom','Téléphone','Inscrit','Dernière connexion','Centres','Sessions','Statut','Actions'].map(x=>h('th',{},x))),
      r.users.map(u=>h('tr',{},h('td',{},u.name),h('td',{},u.phone),h('td',{},fmt(u.createdAt)),h('td',{},fmt(u.lastLoginAt)),h('td',{},u.centers),h('td',{},u.sessions),
        h('td',{},u.disabledAt?h('span',{class:'tag x',title:u.disabledReason},'Suspendu'):h('span',{class:'tag'},'Actif')),
        h('td',{},
          u.disabledAt?h('button',{class:'b',onclick:()=>run(async()=>{await api('POST','/users/'+u.id+'/enable');flash('Compte réactivé.');load()})},'Réactiver')
            :h('button',{class:'b d',onclick:()=>run(async()=>{const reason=prompt('Motif de la suspension ?');if(!reason)return;await api('POST','/users/'+u.id+'/disable',{reason});flash('Compte suspendu.');load()})},'Suspendre'),
          h('button',{class:'b',onclick:()=>run(async()=>{if(!confirm('Déconnecter tous les appareils de '+u.name+' ?'))return;await api('POST','/users/'+u.id+'/revoke-sessions');flash('Sessions fermées.');load()})},'Déconnecter'),
          h('button',{class:'b',onclick:()=>run(async()=>{if(!confirm('Générer un mot de passe temporaire pour '+u.name+' ?'))return;const r=await api('POST','/users/'+u.id+'/reset-password');prompt('Mot de passe temporaire (affiché une seule fois) :',r.password);load()})},'Mot de passe')))))))};
  q.addEventListener('keydown',e=>{if(e.key==='Enter')load()});
  v.replaceChildren(h('div',{style:'display:flex;gap:8px;margin-bottom:12px'},q,h('button',{class:'b p',onclick:load},'Chercher')),list);await load();
}
async function vCenters(v){
  const r=await api('GET','/centers');
  v.replaceChildren(h('div',{class:'tw'},h('table',{},h('tr',{},['Centre','Lieu','Propriétaire(s)','Membres','En garde','Total véhicules','Dernière activité'].map(x=>h('th',{},x))),
    r.centers.map(c=>h('tr',{},h('td',{},c.name),h('td',{},c.location),h('td',{},c.owners),h('td',{},c.members),h('td',{},c.inCustody),h('td',{},c.vehicles),h('td',{},fmt(c.lastActivity)))))));
}
function annForm(a,done){
  const f=Object.assign({title:'',body:'',style:'card',level:'info',audience:'all',dismissible:true,actionLabel:'',actionUrl:'',startsAt:null,endsAt:null,active:true},a||{});
  const loc=d=>d?new Date(new Date(d)-new Date(d).getTimezoneOffset()*60000).toISOString().slice(0,16):'';
  const t=h('input',{maxlength:80,value:f.title}),b=h('textarea',{maxlength:600},f.body);
  const sel=(opts,val)=>{const s=h('select',{},opts.map(([k,l])=>h('option',{value:k,selected:k===val},l)));return s};
  const st=sel([['card','Carte (dans l\'écran)'],['modal','Fenêtre (modal)'],['sheet','Panneau du bas']],f.style);
  const lv=sel([['info','Information'],['success','Succès'],['warning','Attention'],['critical','Critique']],f.level);
  const au=sel([['all','Tout le monde'],['accounts','Comptes connectés']],f.audience);
  const al=h('input',{maxlength:30,value:f.actionLabel,placeholder:'ex. En savoir plus'}), au2=h('input',{value:f.actionUrl,placeholder:'https://…'});
  const s1=h('input',{type:'datetime-local',value:loc(f.startsAt)}),s2=h('input',{type:'datetime-local',value:loc(f.endsAt)});
  const dis=h('input',{type:'checkbox',checked:f.dismissible}),act=h('input',{type:'checkbox',checked:f.active});
  const save=()=>run(async()=>{
    const body={title:t.value,body:b.value,style:st.value,level:lv.value,audience:au.value,dismissible:dis.checked,actionLabel:al.value,actionUrl:au2.value,active:act.checked,startsAt:s1.value?new Date(s1.value).toISOString():null,endsAt:s2.value?new Date(s2.value).toISOString():null};
    if(a)await api('PUT','/announcements/'+a.id,body);else await api('POST','/announcements',body);
    flash('Annonce enregistrée.');done()});
  return h('div',{class:'card'},h('label',{},'Titre'),t,h('label',{},'Message'),b,
    h('div',{class:'row'},h('div',{},h('label',{},'Affichage'),st),h('div',{},h('label',{},'Niveau'),lv),h('div',{},h('label',{},'Public'),au)),
    h('div',{class:'row'},h('div',{},h('label',{},'Bouton (texte, facultatif)'),al),h('div',{},h('label',{},'Bouton (lien https)'),au2)),
    h('div',{class:'row'},h('div',{},h('label',{},'Début (facultatif)'),s1),h('div',{},h('label',{},'Fin (facultatif)'),s2)),
    h('div',{class:'chk'},dis,h('span',{},'L\'utilisateur peut la fermer')),h('div',{class:'chk'},act,h('span',{},'Active')),
    h('button',{class:'b p',onclick:save},'Enregistrer'),h('button',{class:'b',onclick:done},'Annuler'));
}
async function vAnn(v){
  const r=await api('GET','/announcements');
  const form=h('div',{});
  const reload=()=>vAnn(v);
  const L={card:'Carte',modal:'Fenêtre',sheet:'Panneau'};
  v.replaceChildren(h('button',{class:'b p',onclick:()=>form.replaceChildren(annForm(null,reload))},'+ Nouvelle annonce'),h('div',{style:'height:12px'}),form,
    h('div',{class:'tw'},h('table',{},h('tr',{},['Titre','Affichage','Niveau','Public','Période','Statut','Actions'].map(x=>h('th',{},x))),
    r.announcements.map(a=>h('tr',{},h('td',{},h('b',{},a.title),h('div',{class:'mut'},a.body.slice(0,90))),h('td',{},L[a.style]),h('td',{},a.level),h('td',{},a.audience==='all'?'Tous':'Comptes'),h('td',{},fmt(a.startsAt)+' → '+(a.endsAt?fmt(a.endsAt):'sans fin')),
      h('td',{},h('span',{class:'tag'+(a.active?'':' w')},a.active?'Active':'Désactivée')),
      h('td',{},h('button',{class:'b',onclick:()=>run(async()=>{await api('POST','/announcements/'+a.id+'/toggle');reload()})},a.active?'Désactiver':'Activer'),
        h('button',{class:'b',onclick:()=>{form.replaceChildren(annForm(a,reload));scrollTo(0,0)}},'Modifier'),
        h('button',{class:'b d',onclick:()=>run(async()=>{if(!confirm('Supprimer cette annonce ?'))return;await api('DELETE','/announcements/'+a.id);reload()})},'Supprimer')))))));
}
async function vSettings(v){
  const {settings:s}=await api('GET','/settings');
  const mo=h('input',{type:'checkbox',checked:s.maintenanceOn}),mm=h('textarea',{maxlength:400},s.maintenanceMessage);
  const mv=h('input',{value:s.minVersion,placeholder:'ex. 1.2.0 (vide = aucune)'}),lv=h('input',{value:s.latestVersion,placeholder:'ex. 1.3.0'}),uu=h('input',{value:s.updateUrl,placeholder:'https://…'});
  const su=h('input',{type:'checkbox',checked:s.signupsEnabled});
  const sp=h('input',{value:s.supportPhone,placeholder:'+22997000000'}),se=h('input',{value:s.supportEmail,placeholder:'support@exemple.bj'});
  const save=()=>run(async()=>{await api('PUT','/settings',{maintenanceOn:mo.checked,maintenanceMessage:mm.value,minVersion:mv.value,latestVersion:lv.value,updateUrl:uu.value,signupsEnabled:su.checked,supportPhone:sp.value,supportEmail:se.value});flash('Réglages enregistrés.');boot()});
  v.replaceChildren(h('div',{class:'card'},
    h('h2',{},'Maintenance'),h('div',{class:'chk'},mo,h('span',{},'Mettre en maintenance (le serveur refuse les requêtes ; l\'appli reste utilisable hors-ligne et affiche le message)')),h('label',{},'Message affiché'),mm,
    h('h2',{},'Mises à jour'),h('div',{class:'row'},h('div',{},h('label',{},'Version minimale obligatoire'),mv),h('div',{},h('label',{},'Dernière version disponible'),lv)),h('label',{},'Lien de téléchargement (https)'),uu,
    h('p',{class:'mut'},'En dessous de la version minimale, l\'application est bloquée jusqu\'à la mise à jour. Entre la minimale et la dernière, une invitation non bloquante s\'affiche.'),
    h('h2',{},'Inscriptions'),h('div',{class:'chk'},su,h('span',{},'Autoriser la création de nouveaux comptes')),
    h('h2',{},'Support (écran Aide de l\'appli)'),h('div',{class:'row'},h('div',{},h('label',{},'Numéro WhatsApp / appel (format international)'),sp),h('div',{},h('label',{},'E-mail (facultatif)'),se)),
    h('button',{class:'b p',onclick:save},'Enregistrer')));
}
function vPush(me){return v=>{
  const t=h('input',{maxlength:60,placeholder:'Titre'}),b=h('textarea',{maxlength:240,placeholder:'Message'}),a=h('select',{},[['accounts','Agents et gérants (comptes)'],['clients','Clients (espace client)'],['all','Tout le monde']].map(([k,l])=>h('option',{value:k},l)));
  v.replaceChildren(h('div',{class:'card'},me.pushEnabled?null:h('p',{class:'msg err'},'Notifications non configurées sur le serveur (variable FIREBASE_SERVICE_ACCOUNT).'),
    h('label',{},'Destinataires'),a,h('label',{},'Titre'),t,h('label',{},'Message'),b,
    h('button',{class:'b p',onclick:()=>run(async()=>{if(!confirm('Envoyer cette notification ?'))return;const r=await api('POST','/broadcast',{title:t.value,body:b.value,audience:a.value});flash('Envoyé : '+r.accounts+' appareil(s) de comptes, '+r.clients+' de clients.')})},'Envoyer')));
}}
async function vErrors(v){
  const r=await api('GET','/errors');
  if(!r.errors.length){v.replaceChildren(h('div',{class:'card'},'Aucune erreur remontée. 🎉'));return}
  v.replaceChildren(h('p',{class:'mut'},'Une ligne par erreur distincte. « Résolue » la retire de la liste (elle réapparaît si elle se reproduit).'),h('div',{class:'tw'},h('table',{},h('tr',{},['Dernière fois','Fois','Version','Origine','Erreur',''].map(x=>h('th',{},x))),
    r.errors.map(e=>h('tr',{},h('td',{},fmt(e.lastSeen)),h('td',{},e.count),h('td',{},e.version),h('td',{},e.source),
      h('td',{},h('div',{},e.message),e.stack?h('details',{},h('summary',{class:'mut'},'Détail technique'),h('pre',{class:'mut',style:'white-space:pre-wrap;font-size:12px'},e.stack)):null),
      h('td',{},h('button',{class:'b',onclick:()=>run(async()=>{await api('DELETE','/errors/'+e.id);vErrors(v)})},'Résolue')))))));
}
async function vLog(v){
  const r=await api('GET','/log');
  v.replaceChildren(h('div',{class:'tw'},h('table',{},h('tr',{},['Date','Admin','Action','Cible','Détails','IP'].map(x=>h('th',{},x))),
    r.entries.map(e=>h('tr',{},h('td',{},fmt(e.at)),h('td',{},e.admin),h('td',{},e.action),h('td',{},e.target),h('td',{class:'mut'},e.details&&Object.keys(e.details).length?JSON.stringify(e.details).slice(0,160):''),h('td',{class:'mut'},e.ip))))));
}
boot();
`;

export function adminHtml(nonce: string): string {
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex,nofollow"><title>Garde — Administration</title><style nonce="${nonce}">${CSS}</style></head><body><div id="root"></div><script nonce="${nonce}">${JS}</script></body></html>`;
}
