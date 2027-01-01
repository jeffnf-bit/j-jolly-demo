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
console.log('PASS: '+scripts.length+' script blocks parsed; six services and auth guardrails present. No browser integration test performed.');
