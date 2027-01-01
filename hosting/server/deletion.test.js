const {test}=require('node:test');
const assert=require('node:assert/strict');
const common=require('./common');

test('Deletion requires a recent token, ignores a supplied uid and targets only solo expenses', async t=>{
  const removed=[];
  let recent=false;
  const auth={
    verifyIdToken:async(token,checkRevoked)=>{
      assert.equal(checkRevoked,true);
      return {uid:'owner',auth_time:Date.now()/1000-(recent?0:600)};
    },
    deleteUser:async uid=>removed.push('auth/'+uid)
  };
  const db={
    collection:name=>({
      doc:id=>({path:name+'/'+id,delete:async()=>removed.push(name+'/'+id)}),
      where(field,op,value){
        if(name==='expenses')assert.deepEqual([field,op,value],['participantIds','==',['owner']]);
        return {limit:()=>({get:async()=>({empty:true})})};
      }
    }),
    recursiveDelete:async ref=>removed.push(ref.path)
  };
  t.mock.method(common,'services',()=>({auth,db}));
  const handle=require('../api/delete-account');
  async function call(){
    let status=200;
    await handle({method:'POST',headers:{'content-type':'application/json',authorization:'Bearer test'},body:{confirm:true,uid:'other'}},
      {setHeader(){},status(n){status=n;return this},end(){},json(){}});
    return status;
  }
  assert.equal(await call(),401);
  assert.deepEqual(removed,[]);
  recent=true;
  assert.equal(await call(),200);
  assert.deepEqual(removed,['users_public/owner','users/owner','auth/owner']);
});
