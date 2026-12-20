import assert from 'node:assert/strict';

const project = 'demo-wallet';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key';
const db = 'http://127.0.0.1:8080/v1/projects/demo-wallet/databases/(default)/documents';

async function account(label) {
  const response = await fetch(auth, {method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({email: label + '@wallet.test', password: 'SoloEmulador123', returnSecureToken: true})});
  assert.equal(response.status, 200);
  return response.json();
}

async function request(label, method, path, user, body, expected) {
  const headers = {'Content-Type': 'application/json'};
  if (user) headers.Authorization = 'Bearer ' + user.idToken;
  const response = await fetch(db + path, {method, headers, body: body && JSON.stringify(body)});
  const result = await response.json();
  assert.equal(response.status, expected, JSON.stringify(result));
  console.log(label + ' | HTTP ' + response.status + ' | ' + (result.error?.status ?? 'OK'));
  return result;
}

function fields(uid, amount = 30, type = 'income', date = '2026-11-10T12:00:00Z') {
  return {title:{stringValue:'Beca'},category:{stringValue:'Estudios'},
    amount:{doubleValue:amount},type:{stringValue:type},date:{timestampValue:date},
    createdBy:{stringValue:uid},deletedAt:{nullValue:null}};
}

function create(path, uid, amount, type, date) {
  return {writes:[{update:{name:'projects/' + project + '/databases/(default)/documents' + path,
    fields: fields(uid,amount,type,date)},currentDocument:{exists:false},
    updateTransforms:['createdAt','updatedAt'].map(fieldPath => ({fieldPath,setToServerValue:'REQUEST_TIME'}))}]};
}

function update(path, values, transform = []) {
  return {writes:[{update:{name:'projects/' + project + '/databases/(default)/documents' + path,fields:values},
    currentDocument:{exists:true},updateMask:{fieldPaths:Object.keys(values)},
    updateTransforms:[...transform,'updatedAt'].map(fieldPath => ({fieldPath,setToServerValue:'REQUEST_TIME'}))}]};
}

const a = await account('a');
const b = await account('b');
const base = user => '/users/' + user.localId + '/transactions';
const a1 = base(a) + '/a1';
const b1 = base(b) + '/b1';
await request('A crea en su colección', 'POST', ':commit', a, create(a1,a.localId), 200);
await request('B crea en su colección', 'POST', ':commit', b, create(b1,b.localId), 200);
await request('A lee su colección', 'GET', base(a), a, undefined, 200);
await request('B lee su colección', 'GET', base(b), b, undefined, 200);
await request('B intenta leer colección de A', 'GET', base(a), b, undefined, 403);
await request('A intenta leer colección de B', 'GET', base(b), a, undefined, 403);
await request('Lectura anónima', 'GET', base(a), null, undefined, 403);
await request('Monto negativo', 'POST', ':commit', a, create(base(a)+'/invalid',a.localId,-1), 403);
await request('Tipo desconocido', 'POST', ':commit', b, create(base(b)+'/invalid',b.localId,12,'other'), 403);
await request('A edita su movimiento', 'POST', ':commit', a, update(a1,{amount:{doubleValue:45}}), 200);
await request('B intenta editar movimiento de A', 'POST', ':commit', b, update(a1,{amount:{doubleValue:45}}), 403);
await request('A intenta modificar createdAt', 'POST', ':commit', a, update(a1,{createdAt:{timestampValue:'2020-01-01T00:00:00Z'}}), 403);
await request('A intenta falsificar createdBy', 'POST', ':commit', a, update(a1,{createdBy:{stringValue:b.localId}}), 403);
await request('A archiva su movimiento', 'POST', ':commit', a, update(a1,{},['deletedAt']), 200);
const archived = await request('A conserva el documento archivado', 'GET', a1, a, undefined, 200);
assert.ok(archived.fields.deletedAt.timestampValue);
await request('A restaura su movimiento', 'POST', ':commit', a, update(a1,{deletedAt:{nullValue:null}}), 200);
const restored = await request('A recupera el mismo documento', 'GET', a1, a, undefined, 200);
assert.equal(restored.name,archived.name);
assert.ok('nullValue' in restored.fields.deletedAt);
await request('A borra su movimiento', 'DELETE', a1, a, undefined, 200);
await request('B borra su movimiento', 'DELETE', b1, b, undefined, 200);