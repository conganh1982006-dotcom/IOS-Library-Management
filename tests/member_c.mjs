import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {initializeTestEnvironment} from '@firebase/rules-unit-testing';
import {doc, collection, getDocs, getDocFromServer, runTransaction, serverTimestamp, writeBatch} from 'firebase/firestore';

test('B → C: replay Swift writes against the signed-in Firestore Rules', {skip: !process.env.MEMBER_C_TRACE}, async () => {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
  const {seed,steps,issue} = JSON.parse(readFileSync(process.env.MEMBER_C_TRACE,'utf8'),
    (_,v) => v === '__SERVER_TIME__' ? serverTimestamp() : v);
  const env = await initializeTestEnvironment({projectId:'demo-library-v21', firestore:{
    host:'127.0.0.1',port:8080,rules:readFileSync('firebase/firestore.rules','utf8')}});
  try {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async ctx => {
      const db = ctx.firestore(), batch = writeBatch(db);
      for(const [path,data] of Object.entries(seed)) batch.set(doc(db,path),data);
      await batch.commit();
    });
    const dbs = Object.fromEntries(['a','s','r'].map(id=>[id,env.authenticatedContext(id).firestore()]));
    const read = async path => (await getDocFromServer(doc(dbs.a,path))).data();
    for(const step of steps) {
      const db = dbs[step.uid];
      const label = step.writes.map(w=>w.path).join(' ');
      try {
        await runTransaction(db,async tx=>{
          for(const path of step.reads) await tx.get(doc(db,path));
          for(const w of step.writes) tx[w.update?'update':'set'](doc(db,w.path),w.data);
        });
      } catch (err) { throw new Error(label+' → '+err.message); }
      if (label.includes('auditLogs/create-physics')) {
        assert.equal((await read('categories/cat-physics')).name,'Physics');
        assert.equal(await read('books/new'),undefined);
      }
      if (label.includes('auditLogs/save-authors-0')) {
        assert.equal((await read('books/new')).active,false);
        assert.equal(await read('copies/new-save-1'),undefined);
      }
      if (step.writes.some(w => w.path === 'auditLogs/save')) {
        assert.equal((await read('books/new')).active,true);
        assert.deepEqual((await read('books/new')).authorIds,['au-one','au-two','au-three']);
        assert.equal((await read('books/new')).categoryId,'cat-physics');
      }
      if (label.includes('auditLogs/fix1')) assert.equal((await read('copies/new-save-1')).status,'DAMAGED');
      if (label.includes('auditLogs/pay')) assert.equal((await read('fines/t_0_late')).paidVnd,0);
    }
    assert.ok(steps.length >= 25);
    assert.equal((await read('authors/au-one')).name,(await read('authors/au-two')).name);
    assert.equal((await read('authors/au-one')).birthYear,1960);
    assert.equal((await read('authors/au-two')).birthYear,1961);
    assert.equal((await read('authors/au-three')).birthYear,1985);
    assert.deepEqual((await read('books/new')).authorIds,['au-four','au-two','au-five','au-six']);
    assert.equal((await getDocs(collection(dbs.r,'authors'))).size,6);
    assert.equal((await read('books/new')).categoryId,'legacy');
    assert.equal((await getDocs(collection(dbs.r,'categories'))).size,2);
    assert.equal((await read('auditLogs/create-physics')).action,'CATEGORY');
    assert.equal((await read('books/new')).title,'Second title');
    assert.equal((await read('books/new')).synopsis,'Description');
    assert.equal((await read('copies/new-save-1')).status,'AVAILABLE');
    assert.equal((await read('copies/new-save-2')).status,'RETIRED');
    assert.equal((await read('copies/loan-copy')).status,'AVAILABLE');
    assert.equal((await read('damageReports/'+issue)).state,'RESOLVED');
    assert.equal((await read('fines/'+issue+'_damage')).originalVnd,5000);
    const late=await read('fines/t_0_late');
    assert.deepEqual([late.originalVnd,late.paidVnd,late.waivedVnd],[1000,600,400]);
    assert.equal((await read('finePayments/pay')).state,'SUCCESS');
    assert.equal((await read('settings/default')).loanDays,20);
    assert.equal((await read('users/r')).preferences.language,'vi');
    assert.equal((await read('borrowers/card-reg')).active,false);
    console.log('Swift writes checked in '+steps.length+' authenticated commits');
  } finally { await env.cleanup(); }
});
