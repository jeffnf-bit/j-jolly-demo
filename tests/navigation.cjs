const {readFileSync} = require('node:fs');
const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = readFileSync('iphone-finale.html', 'utf8');
const scripts = [...source.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].map(match => match[1]);
const app = scripts.find(script => script.includes('function stagingClient()'));

test('Tutti gli script incorporati hanno sintassi valida', () => {
    for (const script of scripts) new vm.Script(script);
});
test('Il profilo autenticato apre il modulo con i dati del cliente', () => {
    const nodes = new Map(['screen','identity','nav'].map(id => [id, {}]));
    const context = vm.createContext({document: {getElementById: id => nodes.get(id)}});
    vm.runInContext(app.slice(0, app.indexOf('function render()')) +
        app.match(/function render\(\).*$/m)[0] + '\n' +
        app.match(/function profile\(\).*$/m)[0] +
        '\nfunction discover(){} function bookings(){} function worker(){}', context);
    vm.runInContext("S.user={id:'fixture',email:'fixture@example.invalid'}; S.profile={full_name:'Cliente Test'}; go('profile')", context);
    assert.match(nodes.get('screen').innerHTML, /Cliente Test/);
    assert.match(nodes.get('identity').innerHTML, /fixture@example.invalid/);
});
test('Il client di staging rifiuta endpoint remoti', () => {
    const guard = app.slice(app.indexOf('function stagingClient'), app.indexOf('const S='));
    const context = {window:{JJ_STAGING:{url:'https://remote.invalid'}},location:{hostname:'localhost'}};
    assert.throws(() => vm.runInNewContext(guard+';stagingClient()',context), /backend locale/);
});
