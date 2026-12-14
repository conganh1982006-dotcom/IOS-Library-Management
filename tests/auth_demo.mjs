import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {initializeApp,deleteApp} from 'firebase/app';
import {getAuth,connectAuthEmulator,createUserWithEmailAndPassword,signInWithEmailAndPassword,signOut} from 'firebase/auth';
import {getFirestore,connectFirestoreEmulator,doc,getDocFromServer,setDoc,terminate} from 'firebase/firestore';
import {initializeTestEnvironment,assertFails} from '@firebase/rules-unit-testing';
import {readFileSync} from 'node:fs';

test('real local Auth sign-in and session switching enforce different Firestore rights',async()=>{
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:9099');
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
  const projectId='demo-library-v21';
  const env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8080,
    rules:readFileSync(new URL('../firebase/firestore.rules',import.meta.url),'utf8')}});
  const app=initializeApp({projectId,apiKey:'local-emulator',appId:'demo-auth-client'},randomUUID());
  const auth=getAuth(app), db=getFirestore(app);
  connectAuthEmulator(auth,'http://127.0.0.1:9099',{disableWarnings:true});
  connectFirestoreEmulator(db,'127.0.0.1',8080);
  const accounts=[];
  try {
    for(const role of ['BORROWER','STAFF','ADMIN']) {
      const email=randomUUID()+'@example.invalid', password=randomUUID();
      const {user}=await createUserWithEmailAndPassword(auth,email,password);
      accounts.push({email,password,role});
      await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),'users/'+user.uid),
        {active:true,role,borrowerId:role==='BORROWER'?'demo-b':null}));
      await signOut(auth);
    }
    await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),'copies/demo-checked-out'),{status:'BORROWED'}));
    for(const {email,password,role} of accounts) {
      const {user}=await signInWithEmailAndPassword(auth,email,password);
      assert.equal((await getDocFromServer(doc(db,'users/'+user.uid))).data().role,role);
      const read=getDocFromServer(doc(db,'copies/demo-checked-out'));
      if(role==='BORROWER') await assertFails(read); else assert.equal((await read).exists(),true);
      await signOut(auth);
    }
    await assertFails(getDocFromServer(doc(db,'copies/demo-checked-out')));
  } finally {await terminate(db); await deleteApp(app); await env.cleanup();}
});
