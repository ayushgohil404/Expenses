const {services,endpoint,reserve}=require('../server/common');
module.exports=endpoint(async(req,res)=>{
  const token=req.headers.authorization?.match(/^Bearer (.+)$/)?.[1];
  if(!token) return res.status(401).end();
  const {auth,db}=services();
  let user;
  try {user=await auth.verifyIdToken(token,true);} catch {return res.status(401).end();}
  if(!user.email_verified) return res.status(403).end();
  const {payload,model}=req.body?.data||{};
  if(!['gemini-3.5-flash-lite','gemini-flash-lite-latest','gemini-3.5-flash'].includes(model)||
     !Array.isArray(payload?.contents)) return res.status(400).end();
  const key=process.env.GEMINI_API_KEY;
  if(!key) return res.status(503).end();
  if(!await reserve(db,[['ai:'+user.uid,15,86400000],['ai-minute:'+user.uid,6,60000]])) return res.status(429).end();
  const result=await fetch('https://generativelanguage.googleapis.com/v1beta/models/'+model+':generateContent',{
    method:'POST',headers:{'Content-Type':'application/json','x-goog-api-key':key},
    body: JSON.stringify({contents:payload.contents,system_instruction:payload.system_instruction,
      generationConfig:{temperature:0.1,maxOutputTokens:2048,responseMimeType:'application/json'}}),
    signal:AbortSignal.timeout(27000)
  });
  if(!result.ok) return res.status(result.status).end();
  return res.json({result:await result.json()});
});
