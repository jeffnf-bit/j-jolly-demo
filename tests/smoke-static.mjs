import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';

const html = fs.readFileSync('iphone-finale.html','utf8');
const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)].map(m=>m[1]).filter(x=>x.trim());
assert.ok(scripts.length >= 4, 'Expected application scripts');
scripts.forEach((code,i)=>new vm.Script(code,{filename:'inline-script-'+(i+1)+'.js'}));

for(const id of ['cleaning','gardening','babysitting','senior_care','pets','handyman']){
 assert.ok(html.includes(id), 'Missing service '+id);
}
for(const token of ['async function resetPassword()', 'async function updatePassword(e)', 'function jjWorkerRegistration()', "async function jjStartOAuth(provider)", 'function jjStartWorkerOnboarding()']){
 assert.ok(html.includes(token), 'Missing critical onboarding feature: '+token);
}
assert.ok(!/sb_secret_|service_role\s*[:=]/i.test(html), 'Possible private Supabase key in public HTML');
assert.ok(html.includes('Nessun dato viene inviato') || html.includes('candidatura non viene inviata'), 'Document collection must remain disabled before secure onboarding');
const onboarding = fs.readFileSync('worker-onboarding.js','utf8');
new vm.Script(onboarding,{filename:'worker-onboarding.js'});
assert.ok(html.includes('src="worker-onboarding.js"'), 'Worker registration script must be connected to the app');
assert.ok(onboarding.includes("storage.from(BUCKET).upload"), 'Worker document upload must target private storage');
assert.ok(onboarding.includes("rpc('submit_worker_application')"), 'Worker application must submit via the secure RPC');
assert.ok(onboarding.includes("rpc('review_worker_application'"), 'Administrative approval endpoint missing');
assert.ok(onboarding.includes("privacy-lavoratori.html"), 'Worker privacy notice link missing');
const notice = fs.readFileSync('privacy-lavoratori.html','utf8');
assert.ok(notice.includes('BOZZA NON VALIDA'), 'Do not publish without a real privacy notice');
console.log('PASS: '+scripts.length+' inline scripts plus worker onboarding parsed; services, upload logic and privacy warning present. Browser/auth/storage E2E tests still required.');
