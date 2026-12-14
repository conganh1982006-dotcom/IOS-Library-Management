// Run only under firebase emulators:exec. Every test uses the direct client SDK.
import {before,after,beforeEach,test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {initializeTestEnvironment,assertFails,assertSucceeds} from '@firebase/rules-unit-testing';
import {doc,setDoc,updateDoc,getDoc,getDocFromServer,getDocs,collection,query,where,writeBatch,serverTimestamp,
        runTransaction,getCountFromServer} from 'firebase/firestore';

const projectId='demo-library-v21';
const seed=JSON.parse(readFileSync(new URL('../firebase/seed_data.json',import.meta.url))).documents;
const rules=readFileSync(new URL('../firebase/firestore.rules',import.meta.url),'utf8');
const A='AST0001-001', B='THE0001-001', C='AST0001-002', bkA='AST0001', bkB='THE0001';
const policy=seed['settings/default'];
let env;
const db=uid=>env.authenticatedContext(uid).firestore();
const today=()=>Math.floor((Date.now()+25200000)/86400000);
const val=async (s,p)=>(await getDoc(doc(s,p))).data();
const write=(p,data,update=false)=>({p,data,update});
function audit(op,action,targetId,uid,fields={}) {
  return write('auditLogs/'+op,{actorUid:uid,action,targetId,createdAt:serverTimestamp(),note:null,beforeDue:null,afterDue:null,...fields});
}
async function commit(s,writes) {
  const batch=writeBatch(s);
  for(const w of writes) batch[w.update?'update':'set'](doc(s,w.p),w.data);
  await batch.commit();
}
async function fixture(rows) {
  await env.withSecurityRulesDisabled(async ctx=>{
    const s=ctx.firestore();
    await commit(s,Object.entries(rows).map(([p,d])=>write(p,d)));
  });
}
before(async()=>{
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8080');
  env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8080,rules}});
});
after(async()=>{if(env) await env.cleanup();});
beforeEach(async()=>{
  await env.clearFirestore();
  await fixture({...seed,
    'users/r':{active:true,role:'BORROWER',borrowerId:'b'},
    'users/s':{active:true,role:'STAFF'},'users/a':{active:true,role:'ADMIN'},
    'users/z':{active:true,role:'BORROWER',borrowerId:'other'},'users/off':{active:false,role:'STAFF'},
    'borrowers/b':{active:true,uid:'r',displayName:'Demo'},'borrowers/other':{active:true,uid:'z',displayName:'Other'}});
});
function submit(k,books=[bkA,bkB],borrower='b',uid='r') {
  return [audit(k,'SUBMIT',k,uid),write('borrowRequests/'+k,{borrowerId:borrower,bookIds:books,status:'PENDING',
    createdBy:uid,createdAt:serverTimestamp(),handledBy:null,handledAt:null,rejectionReason:null,ticketId:null,lastOp:k})];
}
function decide(k,action,op) {
  return [audit(op,action,k,'s'),write('borrowRequests/'+k,{status:action==='APPROVE'?'APPROVED':'REJECTED',
    handledBy:'s',handledAt:serverTimestamp(),rejectionReason:action==='REJECT'?'Unavailable':null,lastOp:op},true)];
}
function checkout(t,copies=[A,B],books=[bkA,bkB],req=null) {
  const day=today();
  const list=[audit(t,'CHECKOUT',t,'s'),write('loanTickets/'+t,{borrowerId:'b',requestId:req,issuedBy:'s',
    createdAt:serverTimestamp(),issuedDay:day,policy,copyIds:copies,bookIds:books,lastOp:t})];
  copies.forEach((copyId,slot)=>{
    const item=t+'_'+slot;
    list.push(write('loanItems/'+item,{ticketId:t,slot,copyId,bookId:books[slot],borrowerId:'b',dueDay:day+14,
      originalDueDay:day+14,state:'ACTIVE',renewals:0,closedDay:null,closedBy:null,closeMode:null,lastOp:t}),
      write('copies/'+copyId,{status:'BORROWED',activeLoanItemId:item,lastOp:t},true));
  });
  if(req) list.push(write('borrowRequests/'+req,{status:'FULFILLED',ticketId:t,lastOp:t},true));
  return list;
}
function issue(id,copyId,item=null,batchId=id) {
  return write('damageReports/'+id,{copyId,loanItemId:item,batchId,reason:'Torn cover',damageType:null,severity:null,state:'OPEN',
    reportedBy:'s',reportedAt:serverTimestamp(),resolvedBy:null,resolvedAt:null,resolution:null,repairCost:null,lastOp:id});
}
function fine(id,item,kind,op,amount,report=null) {
  return write('fines/'+id,{borrowerId:'b',loanItemId:item,damageReportId:report,kind,reason:'Library assessment',
    originalVnd:amount,paidVnd:0,waivedVnd:0,assessedAt:serverTimestamp(),lastPayment:null,lastOp:op});
}
function close(item,copyId,op,mode='RETURN',fee=0) {
  const lost=mode==='LOST',damaged=mode==='RETURN_DAMAGED';
  const list=[audit(op,mode,item,'s'),write('loanItems/'+item,{state:lost?'LOST':'RETURNED',closedDay:today(),
    closedBy:'s',closeMode:mode,lastOp:op},true),write('copies/'+copyId,{status:lost?'LOST':damaged?'DAMAGED':'AVAILABLE',
    activeLoanItemId:null,lastOp:op,...(damaged?{openIssues:1,lastIssue:op}:{})},true)];
  if(damaged) list.push(issue(op,copyId,item));
  if(fee) list.push(fine(item+'_late',item,'OVERDUE',op,fee));
  return list;
}
function damage(copy,op,open=1,batchId=op) {
  return [audit(op,'DAMAGE',op,'s'),issue(op,copy,null,batchId),
    write('copies/'+copy,{status:'DAMAGED',lastIssue:op,lastOp:op,openIssues:open},true)];
}
function resolve(copy,report,op,remaining) {
  return [audit(op,'RESOLVE',report,'s'),write('damageReports/'+report,{state:'RESOLVED',resolvedBy:'s',resolvedAt:serverTimestamp(),
    resolution:'Repaired',repairCost:0,lastOp:op},true),write('copies/'+copy,{status:remaining?'DAMAGED':'AVAILABLE',
    openIssues:remaining,repairingIssues:0,lastIssue:report,lastOp:op},true)];
}

test('auth, ownership, protected roles and immutable receipts',async()=>{
  const r=db('r'),s=db('s');
  for(const unauth of [env.unauthenticatedContext().firestore(),db('off')])
    await assertFails(getDoc(doc(unauth,'books/'+bkA)));
  await assertSucceeds(getDoc(doc(r,'borrowers/b')));
  await assertFails(getDoc(doc(r,'borrowers/other')));
  await assertFails(updateDoc(doc(r,'users/r'),{role:'ADMIN'}));
  await assertSucceeds(updateDoc(doc(r,'users/r'),{preferences:{language:'vi',darkMode:true}}));
  await assertFails(updateDoc(doc(r,'users/r'),{borrowerId:'other'}));
  await assertFails(updateDoc(doc(r,'users/r'),{preferences:{language:'vi',darkMode:true,role:'STAFF'}}));
  await assertFails(setDoc(doc(s,'users/new'),{role:'ADMIN',active:true}));
  await assertFails(commit(r,submit('forged',[bkA],'other')));
  await assertSucceeds(commit(r,submit('rq')));
  await assertFails(commit(r,[audit('forge','SUBMIT','rq','r')]));
  await assertFails(updateDoc(doc(r,'auditLogs/rq'),{note:'replacement'}));
  await assertSucceeds(getDocs(query(collection(r,'borrowRequests'),where('borrowerId','==','b'))));
  await assertFails(getDocs(collection(r,'borrowRequests')));
  await assertSucceeds(commit(s,decide('rq','REJECT','no')));
  await commit(r,submit('cancelMe',[bkA]));
  const cancel=who=>[audit('cancelled','CANCEL','cancelMe',who),
    write('borrowRequests/cancelMe',{status:'CANCELLED',lastOp:'cancelled'},true)];
  await assertFails(commit(db('z'),cancel('z')));
  await assertSucceeds(commit(r,cancel('r')));
});
test('two-title approved handover, atomic witnesses, late stock change, query availability',async()=>{
  const s=db('s'),r=db('r');
  await commit(r,submit('rq')); await commit(s,decide('rq','APPROVE','yes'));
  const full=checkout('t',[A,B],[bkA,bkB],'rq');
  for(const w of full) await assertFails(commit(s,full.filter(x=>x!==w)));
  await assertFails(commit(s,checkout('bad',[A,B],[bkB,bkA],'rq')));
  await commit(s,checkout('otherTicket',[A],[bkA]));
  await assertFails(commit(s,full));
  assert.equal((await val(s,'borrowRequests/rq')).status,'APPROVED');
  await assertSucceeds(commit(s,checkout('ok',[C,B],[bkA,bkB],'rq')));
  assert.equal((await val(s,'borrowRequests/rq')).status,'FULFILLED');
  assert.equal((await getCountFromServer(query(collection(r,'copies'),where('bookId','==',bkA),where('status','==','AVAILABLE')))).data().count,13);
});
test('same title twice; double loan blocked; two clean returns in one commit',async()=>{
  const s=db('s');
  const race=await Promise.allSettled([commit(s,checkout('x',[A,C],[bkA,bkA])),commit(s,checkout('y',[A,C],[bkA,bkA]))]);
  assert.equal(race.filter(x=>x.status==='fulfilled').length,1);
  const t=race[0].status==='fulfilled'?'x':'y';
  await assertFails(commit(s,checkout('three',[A,C,B],[bkA,bkA,bkB])));
  const two=[...close(t+'_0',A,'ra'),...close(t+'_1',C,'rc')];
  await assertFails(commit(s,two.slice(0,-1)));
  await assertSucceeds(commit(s,two));
});
async function renew(s,item,op,expected,onRead=async()=>{}) {
  function result(p) {
    if(p.actorUid!=='s' || p.targetId!==item || p.action!=='RENEW' || p.beforeDue!==expected) throw Error('Intent mismatch');
    return p.afterDue;
  }
  const attempt=async tx=>{
    const ref=doc(s,'auditLogs/'+op);
    const previous=await tx.get(ref);
    if(previous.exists()) await onRead(true);
    if(previous.exists()) {
      return result(previous.data());
    }
    const it=doc(s,'loanItems/'+item),old=(await tx.get(it)).data();
    if(old.dueDay!==expected) throw Error('Stale intent');
    const ticket=(await tx.get(doc(s,"loanTickets/"+old.ticketId))).data();
    const next=expected+ticket.policy.renewalDays;
    await onRead(false);
    tx.set(ref,audit(op,'RENEW',item,'s',{beforeDue:expected,afterDue:next}).data);
    tx.update(it,{dueDay:next,renewals:old.renewals+1,lastOp:op});
    return next;
  };
  try {
    return await runTransaction(s,attempt);
  } catch(error) {
    // A competing write can be denied by Rules before the SDK reports a version conflict.
    const previous=await getDocFromServer(doc(s,'auditLogs/'+op));
    if(!previous.exists()) throw error;
    return result(previous.data());
  }
}
test('renewal replay, immutable original, overdue rejected and fine required on return',async()=>{
  const s=db('s');
  await commit(s,checkout('t'));
  const it='t_0', start=today()+14;
  assert.equal(await renew(s,it,'one',start),start+7);
  assert.equal(await renew(s,it,'one',start),start+7);
  await assert.rejects(renew(s,it,'one',start+1));
  await assertFails(updateDoc(doc(s,'loanItems/'+it),{originalDueDay:start+8}));
  // Historical fixture supplies a baseline six days overdue.
  await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'loanItems/'+it),{dueDay:today()-6,originalDueDay:today()-13}));
  const a=db('a');
  const updated={...policy,renewalDays:21,rateFirst:5000,updatedBy:'a',lastOp:'policy'};
  await commit(a,[audit('policy','POLICY','default','a',{beforePolicy:policy,afterPolicy:updated}),write('settings/default',updated)]);
  await assertFails(renew(s,it,'late',today()-6));
  await assertFails(commit(s,close(it,A,'short')));
  await assertFails(commit(s,close(it,A,'wrong','RETURN',5000)));
  await assertSucceeds(commit(s,close(it,A,'returned','RETURN',6000)));
  assert.equal((await val(s,'loanItems/t_1')).state,'ACTIVE');
});
test('batch damage, two issues on one copy, start and resolve, repeat blocked',async()=>{
  const s=db('s');
  await commit(s,[...damage(A,'d1',1,'batch'),...damage(B,'d2',1,'batch')]);
  await commit(s,damage(A,'d3',2));
  await commit(s,[audit('repair','START_REPAIR','d1','s'),write('damageReports/d1',{state:'REPAIRING',lastOp:'repair'},true),
    write('copies/'+A,{status:'UNDER_REPAIR',repairingIssues:1,lastIssue:'d1',lastOp:'repair'},true)]);
  await assertFails(commit(s,resolve(A,'d1','early',0)));
  await commit(s,resolve(A,'d1','finished',1));
  await assertFails(commit(s,resolve(A,'d1','again',0)));
  await commit(s,resolve(A,'d3','finished3',0));
  assert.equal((await val(s,'copies/'+A)).status,'AVAILABLE');
});
test('damaged and lost return, charges, part payment, no self-confirm, waiver and retirement',async()=>{
  const s=db('s'),r=db('r'),a=db('a');
  await commit(s,checkout('t'));
  await commit(s,close('t_0',A,'torn','RETURN_DAMAGED'));
  await commit(s,[audit('fx','ASSESS','torn_damage','s'),fine('torn_damage','t_0','DAMAGE','fx',1500,'torn')]);
  await commit(s,close('t_1',B,'gone','LOST'));
  const f='t_1_lost';
  await commit(s,[audit('assess','ASSESS',f,'s'),fine(f,'t_1','LOST_BOOK','assess',10000)]);
  const intent=(k,actor)=>[audit(k,'PAY_START',k,actor),write('finePayments/'+k,{borrowerId:'b',fineId:f,amountVnd:6000,
    mode:'SIMULATED',state:'PENDING',initiatedBy:actor,confirmedBy:null,confirmedAt:null,createdAt:serverTimestamp(),lastOp:k})];
  await commit(r,intent('p','r')); await commit(s,intent('p2','s'));
  const conf=(k,op,actor,total)=>[audit(op,'CONFIRM',k,actor),write('finePayments/'+k,{state:'SUCCESS',confirmedBy:actor,
    confirmedAt:serverTimestamp(),lastOp:op},true),write('fines/'+f,{paidVnd:total,lastPayment:k,lastOp:op},true)];
  await assertFails(commit(r,conf('p','fake','r',6000)));
  await assertFails(commit(s,conf('p2','self','s',6000)));
  await assertFails(commit(s,conf('p','half','s',6000).slice(0,2)));
  await commit(s,conf('p','posted','s',6000));
  await assertFails(commit(s,conf('p','again','s',12000)));
  await assertFails(commit(a,conf('p2','over','a',12000)));
  await assertFails(getDoc(doc(db('z'),'fines/'+f)));
  await assertFails(getDoc(doc(db('z'),'finePayments/p')));
  await assertSucceeds(getDoc(doc(r,'fines/'+f)));
  await commit(s,[audit('w','WAIVE',f,'s',{note:'Approved allowance',beforeWaived:0,afterWaived:4000}),write('fines/'+f,{waivedVnd:4000,lastOp:'w'},true)]);
  await commit(a,[audit('ret','RETIRE',B,'a',{note:'Disposal'}),write('copies/'+B,{status:'RETIRED',lastOp:'ret'},true)]);
});
test('catalog, copy, borrower and policy administration',async()=>{
  const a=db('a'),s=db('s');
  const cat=k=>[audit(k,'CATEGORY',k,'a'),write('categories/'+k,{active:true,name:'Reference',lastOp:k})];
  await assertFails(commit(s,cat('deny')));
  await commit(a,cat('cat'));
  await commit(a,[audit('auth','AUTHOR','au','a'),write('authors/au',{name:'Author',birthYear:null,biography:null,
    nationality:null,portraitUrl:null,active:true,lastOp:'auth'})]);
  await commit(a,[audit('book','BOOK','bnew','a'),write('books/bnew',{...seed['books/'+bkA],categoryId:'cat',
    authorIds:['au'],availableCount:0,lastOp:'book'})]);
  await commit(a,[audit('copy','COPY','cnew','a'),write('copies/cnew',{...seed['copies/'+A],bookId:'bnew',lastOp:'copy'})]);
  await commit(s,[audit('br','BORROWER','new','s'),write('borrowers/new',{uid:null,active:true,displayName:'Demo',lastOp:'br'})]);
  await assertFails(updateDoc(doc(a,'copies/cnew'),{bookId:bkA}));
  const assign=(c,op)=>[audit(op,'COPY',c,'a'),write('copies/'+c,{barcode:'00127',lastOp:op},true)];
  await assertFails(commit(a,assign('cnew','noClaim')));
  await commit(a,[...assign('cnew','hasClaim'),write('barcodeClaims/00127',{ownerId:'cnew'})]);
  await assertFails(commit(a,assign(A,'duplicateCode')));
  const updated={...policy,updatedBy:'a',lastOp:'policy'};
  await assertFails(commit(a,[audit('policy','POLICY','default','a'),write('settings/default',updated)]));
  await commit(a,[audit('policy','POLICY','default','a',{beforePolicy:policy,afterPolicy:updated}),write('settings/default',updated)]);
});

test('Rules access budget with unique receipt paths and one shared role lookup',async()=>{
  const a=db('a');
  const bulk=count=>Array.from({length:count},(_,i)=>{
    const k='bulk'+count+'_'+i;
    return [audit(k,'CATEGORY',k,'a'),write('categories/'+k,{active:true,name:'Reference',lastOp:k})];
  }).flat();
  // getAfter of a sibling write need not cost a separate lookup on this emulator.
  // All pairs have a distinct pre-commit exists(auditLogs/op) plus one shared profile.
  await assertSucceeds(commit(a,bulk(12)));
  await assertSucceeds(commit(a,bulk(19)));
  await assertFails(commit(a,bulk(20)));
  assert.equal((await getDoc(doc(a,'categories/bulk20_0'))).exists(),false);
  assert.equal((await getDoc(doc(a,'auditLogs/bulk20_19'))).exists(),false);
});

test('concurrent renewal intents, same-ID retry, due-day boundary and closed-item protection',async()=>{
  const first=db('s'),second=db('s');
  await commit(first,checkout('boundary',[A],[bkA]));
  const item='boundary_0', due=today();
  await env.withSecurityRulesDisabled(ctx=>updateDoc(doc(ctx.firestore(),'loanItems/'+item),{originalDueDay:due,dueDay:due}));
  const results=await Promise.allSettled([renew(first,item,'left',due),renew(second,item,'right',due)]);
  assert.equal(results.filter(x=>x.status==='fulfilled').length,1);
  const winning=results[0].status==='fulfilled'?'left':'right';
  assert.equal(await renew(first,item,winning,due),due+7);
  const snapshot=await val(first,'loanItems/'+item);
  assert.equal(snapshot.renewals,1);
  assert.equal(snapshot.originalDueDay,due);
  assert.equal(snapshot.dueDay,due+7);
  await commit(first,close(item,A,'closeDay'));
  await assertFails(renew(first,item,'closed',due+7));
});

test('late damaged return requires every companion write in the same commit',async()=>{
  const s=db('s');
  await commit(s,checkout('t',[A],[bkA]));
  const due=today()-11;
  await env.withSecurityRulesDisabled(ctx=>updateDoc(doc(ctx.firestore(),'loanItems/t_0'),{originalDueDay:due,dueDay:due}));
  const writes=close('t_0',A,'tornLate','RETURN_DAMAGED',12000);
  for(const w of writes) await assertFails(commit(s,writes.filter(other=>other!==w)));
  await assertSucceeds(commit(s,writes));
  assert.equal((await val(s,'copies/'+A)).openIssues,1);
  assert.equal((await val(s,'fines/t_0_late')).originalVnd,12000);
});

test('concurrent same-ID renewal reconciles the winning receipt without a second extension',async()=>{
  const s=db('s'),peer=db('s');
  await commit(s,checkout('retry',[A],[bkA]));
  const due=today()+14, observations=[];
  const result=await renew(s,'retry_0','sameIntent',due,async exists=>{
    observations.push(exists);
    if(observations.length===1) await renew(peer,'retry_0','sameIntent',due);
  });
  assert.equal(observations[0],false);
  assert.equal((await val(s,"auditLogs/sameIntent")).afterDue,due+7);
  assert.equal(result,due+7);
  assert.equal((await val(s,'loanItems/retry_0')).renewals,1);
});

test('role and field validation at the client boundary',async()=>{
  const a=db('a'),s=db('s'),r=db('r');
  const denied=[env.unauthenticatedContext().firestore(),db('missing'),db('off'),
    env.authenticatedContext('r',{role:'ADMIN'}).firestore()];
  for(const context of denied) await assertFails(commit(context,checkout('badRole',[A],[bkA])));
  const badTicket=checkout('policyTamper',[A],[bkA]);
  badTicket[1].data.policy={...policy,rateFirst:0};
  await assertFails(commit(s,badTicket));
  const badLine=checkout('wrongOwner',[A],[bkA]);
  badLine[2].data.borrowerId='other';
  await assertFails(commit(s,badLine));
  const badTime=checkout('clock',[A],[bkA]);
  badTime[1].data.issuedDay+=1;
  await assertFails(commit(s,badTime));
  await assertFails(commit(r,submit('tooMany',[bkA,bkA,bkB])));
  const extra=submit('extra');
  extra[1].data.privileged=true;
  await assertFails(commit(r,extra));
  const policyUpdate={...policy,rateFirst:-1,updatedBy:'a',lastOp:'badPolicy'};
  await assertFails(commit(a,[audit('badPolicy','POLICY','default','a',{beforePolicy:policy,afterPolicy:policyUpdate}),
    write('settings/default',policyUpdate)]));
  await assertFails(commit(a,[audit('ret','RETIRE',A,'a',{note:'   '}),write('copies/'+A,{status:'RETIRED',lastOp:'ret'},true)]));
  await commit(s,checkout('real',[A],[bkA]));
  for(const path of ['loanTickets/real','loanItems/real_0']){
    await assertSucceeds(getDoc(doc(r,path)));
    await assertFails(getDoc(doc(db('z'),path)));
  }
  await assertFails(commit(a,[audit('ret2','RETIRE',A,'a',{note:'Disposal'}),write('copies/'+A,{status:'RETIRED',lastOp:'ret2'},true)]));
  await assertFails(commit(r,close('real_0',A,'badReturn')));
});

test('book validation, first ISBN claim, duplicate prevention, archive and catalog availability',async()=>{
  const a=db('a'),s=db('s');
  const book=(id,op,fields)=>[audit(op,'BOOK',id,'a'),write('books/'+id,{...fields,lastOp:op},true)];
  const isbn='9780000000002';
  await assertFails(commit(a,book(bkA,'badTitle',{titleKey:'wrong'})));
  await assertFails(commit(a,book(bkA,'missingAuthor',{authorIds:['unknown']})));
  await assertFails(commit(a,book(bkA,'doubleAuthor',{authorIds:['author-1','author-1']})));
  await assertFails(commit(a,book(bkA,'negativePages',{pageCount:-1})));
  await assertFails(commit(a,book(bkA,'wrongStock',{availableCount:99})));
  await assertFails(commit(a,book(bkA,'missingClaim',{isbn})));
  await commit(a,[...book(bkA,'isbn',{isbn}),write('isbnClaims/'+isbn,{ownerId:bkA})]);
  await assertFails(commit(a,book(bkB,'dupISBN',{isbn})));
  await commit(a,book(bkA,'archive',{active:false}));
  await assertFails(commit(s,checkout('inactive',[A],[bkA])));
});

test('SDK automatically re-reads a changed dependency before committing renewal',async()=>{
  const s=db('s'),peer=db('s');
  await commit(s,checkout('version',[A],[bkA]));
  let attempts=0;
  const due=today()+14;
  await runTransaction(s,async tx=>{
    const profile=(await tx.get(doc(s,'users/s'))).data();
    const item=doc(s,'loanItems/version_0');
    const old=(await tx.get(item)).data();
    assert.equal(profile.role,'STAFF');
    assert.equal(old.dueDay,due);
    attempts++;
    if(attempts===1) await updateDoc(doc(peer,'users/s'),{preferences:{language:'en',darkMode:false}});
    else assert.equal(profile.preferences.language,'en');
    tx.set(doc(s,'auditLogs/versioned'),audit('versioned','RENEW','version_0','s',{beforeDue:due,afterDue:due+7}).data);
    tx.update(item,{dueDay:due+7,renewals:1,lastOp:'versioned'});
  });
  assert.ok(attempts>=2);
  assert.equal((await val(s,'loanItems/version_0')).renewals,1);
});
