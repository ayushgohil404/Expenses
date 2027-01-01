// Local-only account integration check. No production credentials or actual mail.
const assert=require('node:assert/strict');
const path=require('node:path');
const requireServer=require('node:module').createRequire(path.resolve(__dirname,'../hosting/package.json'));
const projectId='demo-monetra';
const authHost='127.0.0.1:9399', dbHost='127.0.0.1:8380';
Object.assign(process.env,{FIREBASE_AUTH_EMULATOR_HOST:authHost,FIRESTORE_EMULATOR_HOST:dbHost,
  GCLOUD_PROJECT:projectId,MONETRA_SERVER_SECRET:'local-only-test-secret-is-never-used-in-production'});
const app=requireServer('firebase-admin/app').initializeApp({projectId});
const db=requireServer('firebase-admin/firestore').getFirestore(app);
const auth=requireServer('firebase-admin/auth').getAuth(app);
const remove=require('../hosting/api/delete-account');
const run=Date.now().toString(36), email='user'+run+'@example.invalid';
let password='demo-password-'+run;
const base='http://'+dbHost+'/v1/projects/'+projectId+'/databases/(default)/documents';
const resource='projects/'+projectId+'/databases/(default)/documents/';
async function api(handler,body,token) {
  let status=200;
  await handler({method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body},
    {setHeader(){},status(n){status=n;return this},end(){},json(){}});
  return status;
}
async function login(method,credentials) {
  const result=await fetch('http://'+authHost+'/identitytoolkit.googleapis.com/v1/accounts:'+method+'?key=demo',
    {method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({...credentials,returnSecureToken:true})});
  assert.equal(result.status,200,method);
  return result.json();
}
async function request(token,url,method='GET',body,status=200){
  const r=await fetch(base+url,{method,headers:{Authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify(body)});
  if(r.status!==status)throw Error(method+' '+url+' returned '+r.status+' expected '+status+' '+(await r.text()).slice(0,360));
}
const str=stringValue=>({stringValue});
async function main(){
  const source=require('node:fs').readFileSync(path.resolve(__dirname,'../firestore.rules'),'utf8');
  const rules=await fetch('http://'+dbHost+'/emulator/v1/projects/'+projectId+':securityRules',{method:'PUT',
    headers:{'content-type':'application/json'},body:JSON.stringify({rules:{files:[{name:'firestore.rules',content:source}]}})});
  assert.equal(rules.status,200,await rules.text());
  const initial=await login('signUp',{email,password});
  await request(initial.idToken,'/users/'+initial.localId,'GET',undefined,403);
  const links=async type=>{
    const res=await fetch('http://'+authHost+'/emulator/v1/projects/'+projectId+'/oobCodes');
    const entry=(await res.json()).oobCodes.find(c=>c.email===email && c.requestType===type);
    assert.ok(entry,type);
    return entry.oobCode;
  };
  await login('sendOobCode',{requestType:'VERIFY_EMAIL',idToken:initial.idToken});
  await login('update',{oobCode:await links('VERIFY_EMAIL')});
  await login('sendOobCode',{requestType:'PASSWORD_RESET',email});
  const reset=await links('PASSWORD_RESET');
  const old=password;
  password='changed-'+run;
  await login('resetPassword',{oobCode:reset,newPassword:password});
  await assert.rejects(login('signInWithPassword',{email,password:old}),{actual:400});
  await assert.rejects(login('resetPassword',{oobCode:reset,newPassword:old}),{actual:400});
  console.log('Firebase verification, reset link, old password rejection and single use passed');
  const {localId:uid,idToken:token}=await login('signInWithPassword',{email,password});
  assert.equal((await auth.getUser(uid)).emailVerified,true);
  const google=address=>login('signInWithIdp',{
    requestUri:'http://localhost',postBody:new URLSearchParams({
      providerId:'google.com',id_token:JSON.stringify({sub:address,email:address,email_verified:true})
    }).toString()
  });
  assert.equal((await google(email)).localId,uid);
  assert.equal((await login('signInWithPassword',{email,password})).localId,uid);
  const otherEmail='google'+run+'@gmail.com';
  const googleFirst=await google(otherEmail);
  await login('update',{idToken:googleFirst.idToken,password});
  assert.equal((await login('signInWithPassword',{email:otherEmail,password})).localId,googleFirst.localId);
  assert.equal((await google(otherEmail)).localId,googleFirst.localId);
  console.log('Both login orders kept the same UID');
  const name='users/'+uid;
  const handle='test_'+run;
  await request(token,'/'+name,'PATCH',{fields:{uid:str(uid),email:str(email),displayName:str('Test User'),
    friendUids:{arrayValue:{values:[]}},username:{nullValue:null},planTier:str('free'),
    hasCompletedOnboarding:{booleanValue:false},createdAt:{integerValue:String(Date.now())}}});
  await request(token,'/'+name);
  const timestamp=fieldPath=>({fieldPath,setToServerValue:'REQUEST_TIME'});
  await request(token,':commit','POST',{writes:[{update:{name:resource+name+'/rateLimits/2026-12-31',
    fields:{friendEmailLookup:{integerValue:'1'}}},updateTransforms:[timestamp('updatedAt')]}]});
  await request(token,':commit','POST',{writes:[
    {update:{name:resource+'usernames/'+handle,fields:{uid:str(uid),username:str(handle),displayName:str('Test User')}},
      updateTransforms:[timestamp('createdAt')]},
    {update:{name:resource+name,fields:{username:str(handle)}},updateMask:{fieldPaths:['username']}}
  ]});
  await request(token,'/'+name+'?updateMask.fieldPaths=hasCompletedOnboarding','PATCH',{fields:{hasCompletedOnboarding:{booleanValue:true}}});
  const second=await login('signUp',{email:'other'+run+'@example.invalid',password});
  await request(second.idToken,'/'+name,'GET',undefined,403);
  await auth.updateUser(second.localId,{emailVerified:true});
  const other=await login('signInWithPassword',{email:second.email,password});
  await request(other.idToken,'/'+name,'GET',undefined,403);
  await request(other.idToken,'/_serverLimits/'+handle,'GET',undefined,403);
  const again=await login('signInWithPassword',{email,password});
  assert.equal(again.localId,uid);
  await request(again.idToken,'/'+name);
  console.log('Signup, username, verification, privacy and returning sign-in passed');
  const solo=db.doc('expenses/solo'+run),shared=db.doc('expenses/shared'+run);
  await request(token,'/expenses/'+solo.id,'PATCH',{fields:{
    id:str(solo.id),title:str('Test lunch'),totalPaise:{integerValue:'24900'},category:str('food'),
    createdAt:{integerValue:String(Date.now())},receiptUrl:{nullValue:null},isSplit:{booleanValue:false},
    paidByUid:str(uid),splitMode:{nullValue:null},participantIds:{arrayValue:{values:[str(uid)]}},
    shares:{mapValue:{fields:{[uid]:{integerValue:'24900'}}}},isSettlement:{booleanValue:false}
  }});
  await request(again.idToken,'/expenses/'+solo.id);
  const importedId = 'import_test_' + run;
  const importFields = {...(await solo.get()).data(), id:importedId, createdByUid:uid,
    createdAt:Date.UTC(2025,0,1)};
  const filter = {structuredQuery:{
    from:[{collectionId:'expenses'}],
    where:{fieldFilter:{field:{fieldPath:'participantIds'},op:'ARRAY_CONTAINS',value:str(uid)}}
  }};
  async function importedRows() {
    const result = await fetch(base+':runQuery',{
      method:'POST',headers:{Authorization:'Bearer '+again.idToken,'content-type':'application/json'},
      body:JSON.stringify(filter)
    });
    assert.equal(result.status,200,await result.clone().text());
    return (await result.json()).filter(row=>row.document?.name.endsWith('/'+importedId)).length;
  }
  assert.equal(await importedRows(),0);
  await request(again.idToken,':commit','POST',{writes:[{
    update:{name:resource+'expenses/'+importedId,fields:{
      id:str(importFields.id),title:str(importFields.title),
      totalPaise:{integerValue:String(importFields.totalPaise)},category:str(importFields.category),
      createdAt:{integerValue:String(importFields.createdAt)},receiptUrl:{nullValue:null},
      isSplit:{booleanValue:false},paidByUid:str(uid),createdByUid:str(uid),splitMode:{nullValue:null},
      participantIds:{arrayValue:{values:[str(uid)]}},
      shares:{mapValue:{fields:{[uid]:{integerValue:String(importFields.totalPaise)}}}},
      isSettlement:{booleanValue:false}
    }},updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}]
  }]});
  assert.equal(await importedRows(),1);
  await request(other.idToken,'/expenses/'+importedId,'GET',undefined,403);
  console.log('Historical import writes and duplicate lookup passed');

  await request(other.idToken,'/expenses/'+solo.id,'GET',undefined,403);
  console.log('Private expense save, reload and access checks passed');
  const ai=require('../hosting/api/ai');
  assert.equal(await api(ai,{data:{action:'report',kind:'answer',response:'Redacted test'}},again.idToken),200);
  const reports=await db.collection(name+'/aiReports').get();
  assert.equal(reports.size,1);
  const report=reports.docs[0].ref;
  await request(other.idToken,'/'+report.path,'GET',undefined,403);
  await request(token,'/'+report.path,'GET',undefined,403);
  await shared.set({participantIds:[uid,other.localId]});
  assert.equal(await api(ai,{data:{action:'reportShared',kind:'person',reason:'Harassment',targetId:other.localId}},again.idToken),200);
  const sharingReports=await db.collection(name+'/sharingReports').get();
  assert.equal(sharingReports.size,1);
  const sharingReport=sharingReports.docs[0].ref;
  await request(other.idToken,'/'+sharingReport.path,'GET',undefined,403);
  assert.equal(await api(remove,{confirm:true},again.idToken),200);
  assert.equal((await sharingReport.get()).exists,false);
  assert.equal((await report.get()).exists,false);
  console.log('AI report storage, access isolation and removal passed');
  assert.equal((await solo.get()).exists,false);
  assert.equal((await shared.get()).exists,true);
  assert.equal((await db.doc(name).get()).exists,false);
  assert.equal((await db.doc('usernames/'+handle).get()).exists,false);
  await assert.rejects(auth.getUser(uid),{code:'auth/user-not-found'});
  await auth.deleteUser(other.localId);
  await shared.delete();
  console.log('Deletion passed. Shared bill retained.');
}
main().catch(e=>{console.error(e.message.slice(0,650));process.exitCode=1}).finally(()=>app.delete());
