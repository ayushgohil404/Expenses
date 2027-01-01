const {test}=require('node:test');
const assert=require('node:assert/strict');
const common=require('./common');

test('only verified users can submit a report under their own account',async t=>{
  const saved=[];
  let verified=false,allowed=true;
  const db={collection:name=>({doc:uid=>({collection:sub=>({
    add:async data=>saved.push({name,uid,sub,data})
  })})})};
  t.mock.method(common,'services',()=>({db,auth:{
    verifyIdToken:async()=>({uid:'owner',email_verified:verified})
  }}));
  t.mock.method(common,'reserve',async(_,limits)=>{
    assert.equal(limits[0][0],'report:owner');
    return allowed;
  });
  const upstream=t.mock.method(global,'fetch',async()=>{throw Error('unexpected AI call');});
  const handler=require('../api/ai');
  async function report(response){
    let status=200;
    await handler({method:'POST',headers:{'content-type':'application/json',authorization:'Bearer test'},
      body:{data:{action:'report',uid:'other',response,kind:'answer',question:'private'}}},
      {setHeader(){},status(n){status=n;return this},end(){},json(body){assert.equal(body.reported,true)}});
    return status;
  }
  assert.equal(await report('text'),403);
  verified=true;
  assert.equal(await report(' '),400);
  assert.equal(await report('x'.repeat(8001)),400);
  allowed=false;
  assert.equal(await report('text'),429);
  allowed=true;
  assert.equal(await report('edited'),200);
  assert.equal(upstream.mock.callCount(),0);
  assert.equal(saved.length,1);
  assert.equal(saved[0].name,'users');
  assert.equal(saved[0].uid,'owner');
  assert.equal(saved[0].sub,'aiReports');
  assert.equal(saved[0].data.response,'edited');
  assert.equal(saved[0].data.question,undefined);
});

test('shared bill reports require membership and store only the reference and reason',async t=>{
  delete require.cache[require.resolve('../api/ai')];
  const saved=[];
  const db={collection:name=>({doc:id=>({
    get:async()=>({exists:true,get:key=>key==='isSplit'||(id==='mine'?['owner']:['other'])}),
    collection:sub=>({add:async data=>saved.push({name,id,sub,data})})
  })})};
  t.mock.method(common,'services',()=>({db,auth:{verifyIdToken:async()=>({uid:'owner',email_verified:true})}}));
  t.mock.method(common,'reserve',async()=>true);
  const handle=require('../api/ai');
  async function run(targetId){
    let status=200;
    await handle({method:'POST',headers:{'content-type':'application/json',authorization:'Bearer test'},
      body:{data:{action:'reportShared',kind:'bill',targetId,reason:'Harassment',title:'private'}}},
      {setHeader(){},status(n){status=n;return this},end(){},json(){}});
    return status;
  }
  assert.equal(await run('foreign'),403);
  assert.equal(await run('mine'),200);
  assert.equal(saved.length,1);
  assert.equal(saved[0].id,'owner');
  assert.equal(saved[0].sub,'sharingReports');
  assert.equal(saved[0].data.title,undefined);
});
