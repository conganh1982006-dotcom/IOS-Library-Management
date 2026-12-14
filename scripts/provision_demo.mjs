// Local-only development utility. Requires both emulators. Passwords are supplied at runtime.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {initializeTestEnvironment} from '@firebase/rules-unit-testing';
import {initializeApp, deleteApp} from 'firebase/app';
import {getAuth,connectAuthEmulator,signInWithEmailAndPassword,createUserWithEmailAndPassword,signOut} from 'firebase/auth';
import {doc,runTransaction} from 'firebase/firestore';

assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:9099');
const projectId='demo-library-v21';
const target=[
  ['BORROWER','borrower@library.example','Borrower Demo'],
  ['STAFF','staff@library.example','Staff Demo'],
  ['ADMIN','admin@library.example','Admin Demo']
];
for(const [role] of target) assert.ok(process.env['LMS_DEMO_'+role+'_PASSWORD']?.length>=6,'Missing password for '+role);
const app=initializeApp({projectId,apiKey:'local-emulator',appId:'demo-provision'});
const auth=getAuth(app);
connectAuthEmulator(auth,'http://127.0.0.1:9099',{disableWarnings:true});
const env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8080}});
try {
  const seed=JSON.parse(readFileSync(new URL('../firebase/seed_data.json',import.meta.url)));
  for(const [role,email,displayName] of target){
    const password=process.env['LMS_DEMO_'+role+'_PASSWORD'];
    let account;
    try {account=await createUserWithEmailAndPassword(auth,email,password);}
    catch(e){if(e.code!=='auth/email-already-in-use')throw e;account=await signInWithEmailAndPassword(auth,email,password);}
    const uid=account.user.uid;
    const borrowerId=role==='BORROWER'?'demo-borrower':null;
    await env.withSecurityRulesDisabled(async ctx=>{
      const s=ctx.firestore();
      await runTransaction(s,async tx=>{
        const u=doc(s,'users/'+uid),profile=await tx.get(u);
        const b=borrowerId?doc(s,'borrowers/'+borrowerId):null,borrower=b?await tx.get(b):null;
        if(profile.exists()){
          assert.equal(profile.data().role,role);assert.equal(profile.data().borrowerId,borrowerId);
        } else tx.set(u,{role,active:true,displayName,borrowerId});
        if(b && borrower.exists())assert.equal(borrower.data().uid,uid);
        if(b && !borrower.exists())tx.set(b,{uid,displayName,active:true});
      });
    });
    await signOut(auth);
    console.log(role,email,uid);
  }
  // Leave existing runtime data intact on subsequent demo starts.
  await env.withSecurityRulesDisabled(async ctx=>{
    const s=ctx.firestore(),entries=Object.entries(seed.documents);
    await runTransaction(s,async tx=>{
      const refs=entries.map(([path])=>doc(s,path));
      const snapshots=await Promise.all(refs.map(ref=>tx.get(ref)));
      for(let i=0;i<refs.length;i++)if(!snapshots[i].exists())tx.set(refs[i],entries[i][1]);
    });
  });
} finally {await env.cleanup();await deleteApp(app);}
