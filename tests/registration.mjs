// Registration contract tests. No calls to a real Firebase project.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { initializeApp, deleteApp } from 'firebase/app';
import { getAuth, connectAuthEmulator, createUserWithEmailAndPassword, sendEmailVerification,
  signInWithEmailAndPassword, signOut, applyActionCode } from 'firebase/auth';
import { getFirestore, connectFirestoreEmulator, doc, getDocFromServer, setDoc, updateDoc, writeBatch,
  serverTimestamp, terminate } from 'firebase/firestore';

const projectId='demo-library-v21';
let env;
before(async()=>{
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:9099');
  env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8080,
    rules:readFileSync(new URL('../firebase/firestore.rules',import.meta.url),'utf8')}});
});
after(async()=>{if(env)await env.cleanup()});
const client=(uid,verified=true,provider='password')=>env.authenticatedContext(uid,{
  email_verified:verified,firebase:{sign_in_provider:provider,identities:{}}}).firestore();
function signup(db, uid, overrides={}, omit='') {
  const k='reg-'+uid, displayName='Nguyễn An';
  const batch=writeBatch(db);
  const rows={
    users:[uid,{displayName,active:true,borrowerId:k,role:'BORROWER'}],
    borrowers:[k,{uid,displayName,active:true,lastOp:k}],
    auditLogs:[k,{action:'REGISTER',actorUid:uid,targetId:k,createdAt:serverTimestamp(),note:null,beforeDue:null,afterDue:null}]
  };
  for(const [collection,[key,row]] of Object.entries(rows)){
    if(omit!==collection)batch.set(doc(db,collection,key),{...row,...overrides[collection]});
  }
  return batch.commit();
}

test('Verified registration creates one linked profile, card and receipt', async()=>{
  const uid=randomUUID(), db=client(uid), k='reg-'+uid;
  await assertSucceeds(signup(db,uid));
  const profile=await getDocFromServer(doc(db,'users',uid));
  assert.equal(profile.data().borrowerId,k);
  assert.equal((await getDocFromServer(doc(db,'borrowers',k))).data().uid,uid);
  assert.equal((await getDocFromServer(doc(db,'auditLogs',k))).data().action,'REGISTER');
  await assertFails(signup(db,uid));
  await assertFails(updateDoc(doc(db,'users',uid),{role:'STAFF'}));
  await assertFails(getDocFromServer(doc(client(randomUUID()),'borrowers',k)));
  await assertSucceeds(updateDoc(doc(db,'users',uid),{preferences:{language:'vi',darkMode:true}}));
});
for(const name of ['users','borrowers','auditLogs']){
  test('Missing '+name+' rolls back the entire registration',async()=>{
    const uid=randomUUID(),db=client(uid);
    await assertFails(signup(db,uid,{},name));
    assert.equal((await getDocFromServer(doc(db,'users',uid))).exists(),false);
  });
}
test('Only the verified email/password owner may register',async()=>{
  const uid=randomUUID();
  for(const db of [env.unauthenticatedContext().firestore(),client(uid,false),client(uid,true,'anonymous'),client(randomUUID())])
    await assertFails(signup(db,uid));
});
for(const [name,changes] of Object.entries({
  admin:{users:{role:'ADMIN'}},staff:{users:{role:'STAFF'}},extra:{users:{isAdmin:true}},
  owner:{borrowers:{uid:'other'}},card:{users:{borrowerId:'other'}},name:{borrowers:{displayName:'Different'}},
  empty:{users:{displayName:'   '},borrowers:{displayName:'   '}},
  inactive:{users:{active:false}},receipt:{auditLogs:{action:'BORROWER'}},fakeActor:{auditLogs:{actorUid:'other'}}
}))test('Reject '+name+' in registration',async()=>{
  const uid=randomUUID();
  await assertFails(signup(client(uid),uid,changes));
});
test('Existing profiles, including disabled staff, and pre-existing cards cannot be overwritten',async()=>{
  for (const kind of ['users','borrowers','auditLogs']) {
    const uid=randomUUID(), key=kind==='users'?uid:'reg-'+uid;
    await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),kind,key),
      kind==='users'?{active:false,role:'STAFF'}:{uid:'someone-else'}));
    await assertFails(signup(client(uid),uid));
  }
});

test('Auth emulator: create, verify email, complete registration, re-login, read and submit',async()=>{
  const app=initializeApp({projectId,apiKey:'demo-local',appId:'demo-registration'},randomUUID());
  const auth=getAuth(app),db=getFirestore(app);
  connectAuthEmulator(auth,'http://127.0.0.1:9099',{disableWarnings:true});
  connectFirestoreEmulator(db,'127.0.0.1',8080);
  const email=randomUUID()+'@example.invalid', password=randomUUID();
  try {
    const {user}=await createUserWithEmailAndPassword(auth,email,password);
    const uid=user.uid, k='reg-'+uid;
    await assertFails(signup(db,uid));
    await sendEmailVerification(user);
    await signOut(auth);
    const res=await fetch('http://127.0.0.1:9099/emulator/v1/projects/'+projectId+'/oobCodes');
    const record=(await res.json()).oobCodes.find(x=>x.email===email && x.requestType==='VERIFY_EMAIL');
    assert.ok(record);
    await applyActionCode(auth,record.oobCode);
    const login=await signInWithEmailAndPassword(auth,email,password);
    assert.equal(login.user.emailVerified,true);
    assert.equal((await getDocFromServer(doc(db,'users',uid))).exists(),false);
    await assertSucceeds(signup(db,uid));
    await signOut(auth);
    await signInWithEmailAndPassword(auth,email,password);
    assert.equal((await getDocFromServer(doc(db,'users',uid))).data().role,'BORROWER');
    assert.equal((await getDocFromServer(doc(db,'borrowers',k))).data().uid,uid);
    const bookId='AST0001';
    const seed=JSON.parse(readFileSync(new URL('../firebase/seed_data.json',import.meta.url))).documents;
    await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),'books',bookId),seed['books/'+bookId]));
    assert.equal((await getDocFromServer(doc(db,'books',bookId))).data().active,true);
    const b=writeBatch(db), op=randomUUID();
    b.set(doc(db,'auditLogs',op),{action:'SUBMIT',actorUid:uid,targetId:op,createdAt:serverTimestamp(),note:null,beforeDue:null,afterDue:null});
    b.set(doc(db,'borrowRequests',op),{borrowerId:k,bookIds:[bookId],status:'PENDING',createdBy:uid,
      createdAt:serverTimestamp(),handledBy:null,handledAt:null,rejectionReason:null,ticketId:null,lastOp:op});
    await assertSucceeds(b.commit());
    assert.equal((await getDocFromServer(doc(db,'borrowRequests',op))).data().borrowerId,k);
  } finally { await terminate(db); await deleteApp(app); }
});
