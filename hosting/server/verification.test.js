const {test}=require('node:test');
const assert=require('node:assert/strict');
test('unauthenticated API requests cannot trigger deletion or AI',async()=>{
  for(const route of ['ai','delete-account']){
    let status;
    await require('../api/'+route)({method:'POST',headers:{'content-type':'application/json'},body:{}},
    {setHeader(){},status(n){status=n;return this},end(){}});
    assert.ok([400,401].includes(status));
  }
});
