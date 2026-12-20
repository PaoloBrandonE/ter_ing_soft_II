import assert from 'node:assert/strict';
import {after,before,test} from 'node:test';
import {readFile} from 'node:fs/promises';
import {initializeTestEnvironment,assertSucceeds,assertFails} from '@firebase/rules-unit-testing';
import {doc,getDoc,setDoc,serverTimestamp,Timestamp} from 'firebase/firestore';

let env;
let alice,bob;
function movement(uid,amount=20) {
  return {title:'Cuaderno',category:'Estudios',amount,type:'expense',
    date:Timestamp.fromDate(new Date('2026-11-10T00:00:00Z')),deletedAt:null,
    createdAt:serverTimestamp(),updatedAt:serverTimestamp(),createdBy:uid};
}
const path='users/a/transactions/tx-001';
before(async()=>{
  env=await initializeTestEnvironment({projectId:'demo-wallet',firestore:{
    rules:await readFile(new URL('../firestore.rules',import.meta.url),'utf8'),
  }});
  alice=env.authenticatedContext('a').firestore();
  bob=env.authenticatedContext('b').firestore();
  await assertSucceeds(setDoc(doc(alice,path),movement('a')));
});
after(async()=>{if(env) await env.cleanup();});
test('lectura propia',async()=>{
  const snapshot=await assertSucceeds(getDoc(doc(alice,path)));
  assert.equal(snapshot.data().title,'Cuaderno');
});
test('lectura ajena',()=>assertFails(getDoc(doc(bob,path))));
test('escritura con monto inválido',()=>assertFails(setDoc(doc(alice,'users/a/transactions/invalid'),movement('a',-1))));