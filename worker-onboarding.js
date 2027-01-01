/* J-Jolly worker onboarding - staged only. Private uploads require logged-in worker.
   Do not collect real identity documents before privacy, retention and admin verification review. */
(function(){
'use strict';
const BUCKET='jj-worker-identity-private';
const ACCEPT=['application/pdf','image/jpeg','image/png'];
const MAX_SIZE=5*1024*1024;
const NOTICE_VERSION='test-only-2027-01-01';
const msg=(x,bad=false)=>{ if(typeof toast==='function')toast(x,bad); else alert(x); };
const q=id=>document.getElementById(id);
const esc=value=>typeof safe==='function'?safe(value):String(value??'');
const attr=x=>esc(x??'');
let activeApplication=null;

function wrap(html){
  const screen=q('screen');
  if(!screen)return;
  screen.innerHTML=html;
  window.scrollTo(0,0);
}
function pickServices(){
 const chosen=[];
 for(const x of S.services){if(q('wa-service-'+x.id)?.checked)chosen.push(x.id);}
 return chosen;
}
function maybeAdminNav(){
 if(S.profile?.role!=='admin')return;
 const n=q('nav');
 if(n && !n.querySelector('[data-jj-admin]')){
   const b=document.createElement('button');
   b.dataset.jjAdmin='1'; b.textContent='Verifiche lavoratori';
   b.onclick=()=>window.jjAdminWorkerApplications();
   n.appendChild(b);
 }
}
const originalNav=window.nav;
const originalWorker=window.worker;
if(typeof originalNav==='function'){
 window.nav=function(){originalNav();maybeAdminNav();};
}
window.jjWorkerRegistration=function(){
 if(S?.user && S?.sb){S.view='worker'; return window.worker();}
 return jjStartWorkerOnboarding();
};
window.worker=async function(){
 if(!S.sb||!S.user) return jjStartWorkerOnboarding();
 if(!S.worker){
   wrap('<div class="card"><h1>Registrazione per lavorare con J-Jolly</h1>'+
   '<p>Accedi al percorso di candidatura. I dati non saranno pubblici e il profilo resterà in attesa di verifica.</p>'+
   '<button class="btn" onclick="becomeWorker()">Crea profilo lavoratore</button>'+
   '<p class="muted">Ambiente di collaudo: non inviare documenti autentici.</p></div>');
   return;
 }
 const response=await S.sb.from('worker_applications').select('*').eq('user_id',S.user.id).maybeSingle();
 if(response.error){msg('Candidatura non disponibile: '+response.error.message,true);return;}
 activeApplication=response.data;
 const d=response.data||{};
 const status=d.status||'draft';
 const review=status!=='draft';
 let fields='';
 const field=(title,id,type,value,extra='')=>'<label>'+title+
   '<input id="'+id+'" type="'+type+'" value="'+attr(value)+'" '+extra+'></label>';
 const checks=S.services.map(s=>'<label class="jj-opt"><input type="checkbox" id="wa-service-'+esc(s.id)+'"'+
   ((d.offered_services||[]).includes(s.id)?' checked':'')+'> '+esc(s.label)+'</label>').join('');
 const options='<div class="jj-worker-grid">'+checks+'</div>';
 const resultMessage= status==='submitted'?'Candidatura inviata: in attesa di verifica amministrativa.':
   status==='approved'?'Candidatura approvata. Il profilo potrà diventare disponibile dopo il completamento dei controlli.':
   status==='rejected'?'Candidatura non approvata. Contatta il supporto per chiarimenti.':'Completa i dati, salva e allega i documenti.';
 const info='<div class="alert"><strong>Ambiente di prova.</strong> Le informazioni inserite vengono conservate in Supabase. '+
   'Non inserire dati o documenti autentici finché non è stata approvata e pubblicata l’informativa sul trattamento dei dati personali.</div>';
 if(review){
   if(status==='approved' && typeof originalWorker==='function'){
     await originalWorker();
     q('screen')?.insertAdjacentHTML('afterbegin','<div class="card ok">Candidatura approvata. Puoi gestire tariffe, categorie e disponibilità. Il profilo è visibile quando imposti la disponibilità attiva.</div>');
     return;
   }
   wrap('<h1>Area lavoratore</h1>'+info+'<div class="card"><h2>Stato: '+esc(status)+'</h2><p>'+resultMessage+'</p>'+
   '<p>Nome: '+esc(d.legal_name)+'</p><p>Città: '+esc(d.city)+'</p>'+
   '<p>Documento identità: '+(d.identity_path?'caricato':'mancante')+'</p>'+
   '<p>Qualifiche: '+(d.qualifications_path?'caricate':'facoltative')+'</p>'+
   (d.review_notes?'<p>Note amministratore: '+esc(d.review_notes)+'</p>':'')+
   '<button class="btn alt" onclick="go(\'discover\')">Torna ai servizi</button></div>');
   return;
 }
 wrap('<h1>Diventa professionista J-Jolly</h1>'+info+
 '<div class="card"><h2>1. Dati personali</h2><form id="jj-full-worker-form" onsubmit="jjSubmitWorkerApplication(event)">'+
 field('Nome e cognome*','wa-name','text',d.legal_name||S.profile?.full_name||'','required minlength="3" maxlength="120" autocomplete="name"')+
 field('Data di nascita*','wa-dob','date',d.birth_date||'','required')+
 field('Telefono*','wa-phone','tel',d.phone||S.profile?.phone||'','required minlength="6" autocomplete="tel"')+
 field('Indirizzo di residenza*','wa-address','text',d.street_address||'','required minlength="5" autocomplete="street-address"')+
 '<div class="jj-two">'+field('Città*','wa-city','text',d.city||S.profile?.city||'','required minlength="2" autocomplete="address-level2"')+
 field('CAP*','wa-postcode','text',d.postal_code||S.profile?.postal_code||'','required minlength="4" autocomplete="postal-code"')+'</div>'+
 '<h2>2. Informazioni professionali</h2><p>Seleziona uno o più servizi:</p>'+options+
 '<label>Esperienza e qualifiche<textarea id="wa-experience" maxlength="1600" rows="3">'+esc(d.experience||'')+'</textarea></label>'+
 field('Tariffa richiesta €/ora*','wa-rate','number',d.requested_hourly_rate_cents?String(d.requested_hourly_rate_cents/100):'','required min="1" max="1000" step="0.5"')+
 '<h2>3. Documenti riservati</h2><p>File PDF, JPG o PNG, massimo 5 MB ciascuno. I documenti NON sono pubblici.</p>'+
 '<label>Documento di identità*<input id="wa-identity" type="file" accept=".pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png"></label>'+
 '<p class="muted">Documento attualmente: '+(d.identity_path?'presente nell’archivio privato':'non caricato')+'</p>'+
 '<label>Attestati / qualifiche (facoltativi)<input id="wa-qualification" type="file" accept=".pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png"></label>'+
 '<p class="muted">Allegati qualifiche: '+(d.qualifications_path?'presenti':'non caricati')+'</p>'+
 '<h2>4. Privacy e candidatura</h2>'+
 '<label class="jj-opt"><input id="wa-privacy" type="checkbox"> Ho letto la <a href="privacy-lavoratori.html" target="_blank" rel="noopener noreferrer">bozza di informativa privacy</a> (versione di prova; non utilizzabile per la raccolta pubblica).</label>'+
 '<p class="muted">La candidatura non viene approvata automaticamente. L’accesso è limitato al titolare dell’account e agli amministratori abilitati.</p>'+
 '<div class="jj-actions"><button type="button" class="btn alt" onclick="jjSaveWorkerApplication()">Salva bozza</button>'+
 '<button type="submit" class="btn">Invia candidatura di prova</button></div>'+
 '</form></div>');
};
function getPayload(){
 if(!S.user)throw new Error('Accedi prima di inviare la candidatura');
 const rate=Math.round(Number(q('wa-rate').value)*100);
 if(!(rate>=100 && rate<=100000))throw new Error('Tariffa non valida');
 const services=pickServices();
 if(!services.length)throw new Error('Seleziona almeno un servizio');
 const dob=q('wa-dob').value;
 const age=(Date.now()-new Date(dob).getTime())/(365.2425*24*3600*1000);
 if(!dob||age<18)throw new Error('È necessario avere almeno 18 anni');
 return {
   user_id:S.user.id,legal_name:q('wa-name').value.trim(),birth_date:dob,
   phone:q('wa-phone').value.trim(),street_address:q('wa-address').value.trim(),
   city:q('wa-city').value.trim(),postal_code:q('wa-postcode').value.trim(),
   experience:q('wa-experience').value.trim(),offered_services:services,
   requested_hourly_rate_cents:rate,status:'draft',
   privacy_notice_version:q('wa-privacy').checked?NOTICE_VERSION:null,
   privacy_accepted_at:q('wa-privacy').checked?new Date().toISOString():null
 };
}
window.jjSaveWorkerApplication=async function(){
 try {
  if(!q('jj-full-worker-form')?.reportValidity())return false;
  const payload=getPayload();
  const response=await S.sb.from('worker_applications').upsert(payload,{onConflict:'user_id'}).select('user_id,status').single();
  if(response.error)throw response.error;
  activeApplication={...(activeApplication||{}),...payload};
  msg('Bozza salvata in modo riservato');
  return true;
 }catch(e){msg('Impossibile salvare: '+(e.message||e),true);return false;}
};
async function uploadSelected(inputId,label){
 const file=q(inputId)?.files?.[0];
 if(!file)return null;
 if(!ACCEPT.includes(file.type)||file.size<=0||file.size>MAX_SIZE)throw new Error(label+': usa PDF/JPG/PNG fino a 5 MB');
 const ext=file.type==='application/pdf'?'pdf':file.type==='image/png'?'png':'jpg';
 const path=S.user.id+'/'+label+'-'+crypto.randomUUID()+'.'+ext;
 const out=await S.sb.storage.from(BUCKET).upload(path,file,{contentType:file.type,upsert:false,cacheControl:'0'});
 if(out.error)throw new Error(label+': '+out.error.message);
 return path;
}
window.jjSubmitWorkerApplication=async function(ev){
 if(ev)ev.preventDefault();
 if(!q('jj-full-worker-form')?.reportValidity())return;
 if(!q('wa-privacy').checked){msg('Leggi e conferma l’informativa di prova',true);return;}
 const submit=q('jj-full-worker-form').querySelector('[type=submit]');
 submit.disabled=true;
 try{
  const saved=await window.jjSaveWorkerApplication();
  if(!saved) return;
  const identity=await uploadSelected('wa-identity','identity');
  const qualification=await uploadSelected('wa-qualification','qualification');
  const patch={};
  if(identity)patch.identity_path=identity;
  if(qualification)patch.qualifications_path=qualification;
  if(Object.keys(patch).length){
   const r=await S.sb.from('worker_applications').update(patch).eq('user_id',S.user.id).eq('status','draft');
   if(r.error)throw r.error;
   activeApplication={...(activeApplication||{}),...patch};
  }
  if(!identity && !activeApplication?.identity_path)throw new Error('Allega un documento di identità');
  const r=await S.sb.rpc('submit_worker_application');
  if(r.error)throw r.error;
  msg('Candidatura inviata per la verifica; non è ancora approvata.');
  await window.worker();
 }catch(e){msg('Invio non riuscito: '+(e.message||e),true);}
 finally{if(submit.isConnected)submit.disabled=false;}
};
window.jjAdminWorkerApplications=async function(){
 if(S.profile?.role!=='admin'){msg('Accesso riservato agli amministratori',true);return;}
 const r=await S.sb.from('worker_applications')
  .select('user_id,legal_name,city,phone,offered_services,identity_path,qualifications_path,status,experience,submitted_at')
  .eq('status','submitted').order('submitted_at',{ascending:true}).limit(100);
 if(r.error){msg(r.error.message,true);return;}
 const rows=r.data||[];
 const cards=rows.map(a=>'<div class="card"><h2>'+esc(a.legal_name)+'</h2><p>'+esc(a.city)+' · '+esc(a.phone)+'</p>'+
 '<p>Servizi: '+esc((a.offered_services||[]).join(', '))+'</p>'+
 '<p>'+esc(a.experience||'')+'</p>'+
 '<button class="btn alt" data-jj-file="'+esc(a.identity_path||'')+'">Scarica documento identità</button>'+
 (a.qualifications_path?'<button class="btn alt" data-jj-file="'+esc(a.qualifications_path)+'">Scarica qualifiche</button>':'')+
 '<label>Motivazione (facoltativa)<input id="wa-admin-note-'+esc(a.user_id)+'" maxlength="1000"></label>'+
 '<button class="btn" data-jj-user="'+esc(a.user_id)+'" data-jj-approve="1">Approva</button>'+
 '<button class="btn red" data-jj-user="'+esc(a.user_id)+'" data-jj-approve="0">Rifiuta</button></div>').join('');
 wrap('<h1>Verifica candidature lavoratori</h1><p class="alert">Documenti riservati: non condividere fuori dai canali autorizzati.</p>'+
 (cards||'<div class="card">Non ci sono candidature in attesa.</div>')+
 '<button class="btn alt" onclick="go(\'discover\')">Torna all’app</button>');
 q('screen').querySelectorAll('[data-jj-file]').forEach(b=>b.onclick=()=>window.jjDownloadWorkerFile(b.dataset.jjFile));
 q('screen').querySelectorAll('[data-jj-user]').forEach(b=>b.onclick=()=>window.jjReviewWorker(b.dataset.jjUser,b.dataset.jjApprove==='1'));
};
window.jjDownloadWorkerFile=async function(path){
 if(S.profile?.role!=='admin' || !path){msg('Operazione non autorizzata',true);return;}
 const r=await S.sb.storage.from(BUCKET).download(path);
 if(r.error){msg(r.error.message,true);return;}
 const url=window.URL.createObjectURL(r.data);
 const a=document.createElement('a');
 a.href=url;a.download=path.split('/').pop();document.body.appendChild(a);a.click();a.remove();
 setTimeout(()=>window.URL.revokeObjectURL(url),20000);
};
window.jjReviewWorker=async function(uid,approved){
 if(S.profile?.role!=='admin')return;
 if(!confirm((approved?'Approvare':'Rifiutare')+' questa candidatura?'))return;
 const note=q('wa-admin-note-'+uid)?.value||'';
 const r=await S.sb.rpc('review_worker_application',{p_user:uid,p_approve:approved,p_notes:note});
 if(r.error){msg(r.error.message,true);return;}
 msg(approved?'Candidatura approvata':'Candidatura rifiutata');
 await window.jjAdminWorkerApplications();
};
const css=document.createElement('style');css.textContent='.jj-two{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:16px}.jj-worker-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:8px;margin:12px 0}.jj-opt{display:flex;align-items:flex-start;gap:8px;line-height:1.5}.jj-opt input{width:auto;margin:5px 0}.jj-actions{display:flex;flex-wrap:wrap;gap:10px}.jj-actions button{flex:1 1 190px}.jj-actions button:disabled{opacity:.5}';
document.head.appendChild(css);
})();