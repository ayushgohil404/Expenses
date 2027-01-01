const {test}=require('node:test');
const assert=require('node:assert/strict');
const {generate}=require('./ai-providers');
const env={GEMINI_API_KEY:'primary',GROQ_API_KEY:'backup'};
const request={model:'gemini-flash-lite-latest',allowGroq:true,payload:{
  system_instruction:{parts:[{text:'Read expenses'}]},
  contents:[{role:'user',parts:[{text:'coffee 20'}]}]
}};
const text='{"expenses":[{"title":"coffee"}]}';
const gemini={candidates:[{content:{parts:[{text}]}}]};
const backup={choices:[{finish_reason:'stop',message:{content:text}}]};
test('Gemini success keeps the request on Gemini',async()=>{
  let calls=0;
  const reply=await generate(request,env,async(url,opts)=>{
    calls++;
    assert.equal(opts.headers.Authorization,undefined);
    assert.ok(url.startsWith('https://generativelanguage.googleapis.com/'));
    return Response.json(gemini);
  });
  assert.deepEqual(reply.result,gemini);
  assert.equal(calls,1);
});
for(const reason of [429,503,404,'network','invalid-output']){
  test('one fallback after '+reason,async()=>{
    let calls=0;
    const reply=await generate(request,env,async(url,opts)=>{
      if(++calls===1){
        if(reason==='network') throw Error('offline');
        if(reason==='invalid-output')return Response.json({candidates:[]});
        return Response.json({}, {status:reason});
      }
      assert.equal(opts.headers.Authorization,'Bearer backup');
      assert.equal(opts.headers['x-goog-api-key'],undefined);
      assert.equal(url,'https://api.groq.com/openai/v1/chat/completions');
      assert.equal(JSON.parse(opts.body).messages[1].content[0].text,'coffee 20');
      return Response.json(backup);
    });
    assert.equal(calls,2);
    assert.equal(reply.result.candidates[0].content.parts[0].text,text);
  });
}
test('receipt fallback preserves inline image and text',async()=>{
  const image=structuredClone(request);
  image.payload.contents[0].parts.push({inline_data:{mime_type:'image/jpeg',data:'YWJj'}});
  const reply=await generate(image,{GROQ_API_KEY:'test'},async(_,opts)=>{
    assert.equal(JSON.parse(opts.body).messages[1].content[1].image_url.url,'data:image/jpeg;base64,YWJj');
    return Response.json(backup);
  });
  assert.equal(reply.status,200);
});
test('no second provider for refusals or older clients',async()=>{
  let calls=0;
  const reply=await generate(request,env,async()=>{
    calls++;
    return Response.json({promptFeedback:{blockReason:'SAFETY'}});
  });
  assert.equal(reply.status,422);
  await generate({...request,allowGroq:false},env,async()=>{calls++;return Response.json({},{status:503});});
  assert.equal(calls,2);
});
test('provider error details never reach the app',async()=>{
  assert.deepEqual(await generate(request,env,async()=>Response.json({error:'private'},{status:503})),{status:503});
});
test('app quota rejection stops both providers before any upstream call',async t=>{
  const common=require('./common');
  let reservations=0;
  t.mock.method(common,'services',()=>({
    auth:{verifyIdToken:async()=>({uid:'demo',email_verified:true})},db:{}
  }));
  t.mock.method(common,'reserve',async()=>{reservations++;return false;});
  const upstream=t.mock.method(global,'fetch',async()=>Response.json(gemini));
  const approved=process.env.GEMINI_PRIVATE_DATA_APPROVED;
  process.env.GEMINI_PRIVATE_DATA_APPROVED='true';
  const old=process.env.GEMINI_API_KEY;
  process.env.GEMINI_API_KEY='test';
  t.after(()=>{
    if(approved===undefined) delete process.env.GEMINI_PRIVATE_DATA_APPROVED;
    else process.env.GEMINI_PRIVATE_DATA_APPROVED=approved;
    if(old===undefined) delete process.env.GEMINI_API_KEY;
    else process.env.GEMINI_API_KEY=old;
    delete require.cache[require.resolve('../api/ai')];
  });
  let status;
  await require('../api/ai')({method:'POST',headers:{'content-type':'application/json',authorization:'Bearer demo'},body:{data:request}},
    {setHeader(){},status(n){status=n;return this},end(){}});
  assert.equal(status,429);
  assert.equal(reservations,1);
  assert.equal(upstream.mock.callCount(),0);
});
