// Isolated engine probe for a single operation. The application rules are restored in finally.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {initializeTestEnvironment,assertSucceeds,assertFails} from '@firebase/rules-unit-testing';
import {doc,getDocFromServer,writeBatch} from 'firebase/firestore';

test('Emulator engine permits ten distinct lookups on one get and denies eleven',async()=>{
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
  const configure=rules=>initializeTestEnvironment({
    projectId:'demo-library-v21',firestore:{host:'127.0.0.1',port:8080,rules}
  });
  const application=readFileSync(new URL('../firebase/firestore.rules',import.meta.url),'utf8');
  const lookups=n=>Array.from({length:n},(_,i)=>
    'exists(/databases/$(database)/documents/probeInputs/input'+i+')').join(' && ');
  // These read-only test rules are unrelated to the business collections.
  const probe=`rules_version = '2';
    service cloud.firestore {
      match /databases/{database}/documents {
        match /probeResults/ten { allow get: if request.auth.uid=='budget' && ${lookups(10)}; }
        match /probeResults/eleven { allow get: if request.auth.uid=='budget' && ${lookups(11)}; }
      }
    }`;
  const env=await configure(probe);
  try {
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore(), batch=writeBatch(db);
      for(let i=0;i<11;i++) batch.set(doc(db,'probeInputs/input'+i),{active:true});
      for(const key of ['ten','eleven']) batch.set(doc(db,'probeResults/'+key),{active:true});
      await batch.commit();
    });
    const db=env.authenticatedContext('budget').firestore();
    await assertSucceeds(getDocFromServer(doc(db,'probeResults/ten')));
    await assertFails(getDocFromServer(doc(db,'probeResults/eleven')));
  } finally {
    await env.cleanup();
    const restored=await configure(application);
    await restored.cleanup();
  }
});
