const {test}=require('node:test');
const assert=require('node:assert/strict');
const common=require('./common');
const mail=require('nodemailer');
const signupPath=require.resolve('../api/signup');

test('a verified signup requires the emailed code and consumes it once',async t=>{
  const docs=new Map();
  const db={
    collection:name=>({doc:id=>({key:name+id,set(value){docs.set(this.key,value)}})}),
    runTransaction:async fn=>fn({
      get:ref=>({data:()=>docs.get(ref.key)}),
      update:(ref,patch)=>Object.assign(docs.get(ref.key),patch),
      delete:ref=>docs.delete(ref.key)
    })
  };
  const users=[];
  let message;
  t.mock.method(common,'services',()=>({db,auth:{createUser:data=>users.push(data)}}));
  t.mock.method(common,'reserve',async()=>true);
  t.mock.method(mail,'createTransport',()=>({sendMail:data=>{message=data}}));
  Object.assign(process.env,{BREVO_API_KEY:"",SMTP_HOST:'test.invalid',SMTP_USER:'test',SMTP_PASS:'test',MONETRA_SERVER_SECRET:'fixture-only-not-a-production-secret'});
  const handle=require(signupPath);
  const call=async body=>{
    let status=200;
    await handle({method:'POST',headers:{'content-type':'application/json'},body:{email:'test@example.invalid',...body}},
      {setHeader(){},status(n){status=n;return this},end(){},json(){}});
    return status;
  };
  assert.equal(await call({action:'ready'}),200);
  assert.equal(docs.size,0);
  assert.equal(message,undefined);
  assert.equal(await call({action:'send'}),200);
  const code=message.text.match(/\d{6}/)[0];
  assert.equal(users.length,0);
  const verify={action:'verify',password:'fixture-only',code};
  assert.equal(await call({...verify,code:'000000'}),401);
  assert.equal(await call(verify),200);
  assert.equal(users[0].emailVerified,true);
  assert.equal(await call(verify),401);
  assert.equal(users.length,1);
  await call({action:'send'});
  const next=message.text.match(/\d{6}/)[0];
  for(let i=0;i<5;i++) assert.equal(await call({...verify,code:'000000'}),401);
  assert.equal(await call({...verify,code:next}),401);
  await call({action:'send'});
  for(const doc of docs.values())doc.expires=0;
  assert.equal(await call({...verify,code:message.text.match(/\d{6}/)[0]}),401);
  assert.equal(users.length,1);
  mail.createTransport.mock.mockImplementation(()=>({sendMail:async()=>{throw Error('offline')}}));
  assert.equal(await call({action:'send'}),502);
  assert.equal(docs.size,0);
});

test('unauthenticated API requests cannot trigger deletion or AI',async()=>{
  for(const route of ['ai','delete-account']){
    let status;
    await require('../api/'+route)({method:'POST',headers:{'content-type':'application/json'},body:{}},
    {setHeader(){},status(n){status=n;return this},end(){}});
    assert.ok([400,401].includes(status));
  }
});

test('Brevo delivery uses the verified sender and recipient and checks failure',async t=>{
  const {sendCode}=require('./mail');
  process.env.BREVO_API_KEY='test-only';
  const send=t.mock.method(globalThis,'fetch',async(url,options)=>{
    assert.equal(url,'https://api.brevo.com/v3/smtp/email');
    assert.equal(options.headers['api-key'],'test-only');
    const message=JSON.parse(options.body);
    assert.equal(message.to[0].email,'recipient@example.invalid');
    assert.match(message.textContent,/123456/);
    assert.match(message.htmlContent,/123456/);
    assert.match(message.htmlContent,/10 minutes/);
    return {ok:true};
  });
  await sendCode('recipient@example.invalid','123456');
  send.mock.mockImplementation(async()=>({ok:false,status:401,json:async()=>({})}));
  await assert.rejects(sendCode('recipient@example.invalid','123456'));
});
