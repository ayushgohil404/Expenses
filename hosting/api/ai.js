const {generate}=require('../server/ai-providers');
const {services,endpoint,reserve}=require('../server/common');
module.exports=endpoint(async(req,res)=>{
  const token=req.headers.authorization?.match(/^Bearer (.+)$/)?.[1];
  if(!token) return res.status(401).end();
  const {auth,db}=services();
  let user;
  try {user=await auth.verifyIdToken(token,true);} catch {return res.status(401).end();}
  if(!user.email_verified) return res.status(403).end();
  if (req.body?.data?.action === 'reportShared') {
    const {targetId,kind,reason}=req.body.data;
    if (!['person','bill'].includes(kind) || typeof targetId !== 'string' ||
        !/^[A-Za-z0-9_-]{1,128}$/.test(targetId) || targetId===user.uid ||
        !['Harassment','Spam or impersonation','Inappropriate content','Other'].includes(reason))
      return res.status(400).end();
    if (!await reserve(db,[['report:'+user.uid,20,86400000]])) return res.status(429).end();
    if (kind==='bill') {
      const bill=await db.collection('expenses').doc(targetId).get();
      if (!bill.exists || !bill.get('isSplit') ||
          !bill.get('participantIds')?.includes(user.uid)) return res.status(403).end();
    }
    await db.collection('users').doc(user.uid).collection('sharingReports').add({
      kind,targetId,reason,createdAt:new Date(),status:'pending'
    });
    return res.json({reported:true});
  }
  if (req.body?.data?.action === 'report') {
    const {response, kind} = req.body.data;
    if (!['summary','answer'].includes(kind) || typeof response !== 'string'
        || !response.trim() || response.length > 8000) return res.status(400).end();
    if (!await reserve(db,[['report:'+user.uid,20,86400000]])) return res.status(429).end();
    await db.collection('users').doc(user.uid).collection('aiReports').add({
      kind, response:response.trim(), createdAt:new Date(), status:'pending'
    });
    return res.json({reported:true});
  }
  const {payload,model}=req.body?.data||{};
  if(!['gemini-3.5-flash-lite','gemini-flash-lite-latest','gemini-3.5-flash'].includes(model)||
     !Array.isArray(payload?.contents)) return res.status(400).end();
  const allowGroq = req.body.data.allowGroq === true;
  if (!payload.contents.length) return res.status(400).end();
  // Never route personal inputs to unpaid Gemini by default.
  const providers={
    GEMINI_API_KEY:process.env.GEMINI_PRIVATE_DATA_APPROVED==='true' ? process.env.GEMINI_API_KEY : undefined,
    GROQ_API_KEY:process.env.GROQ_API_KEY, GROQ_MODEL:process.env.GROQ_MODEL
  };
  if (!providers.GEMINI_API_KEY && !(allowGroq && providers.GROQ_API_KEY)) return res.status(503).end();
  if(!await reserve(db,[['ai:'+user.uid,15,86400000],['ai-minute:'+user.uid,6,60000]])) return res.status(429).end();
  const {status,result}=await generate({model,payload,allowGroq},providers);
  if (status !== 200) return res.status(status).end();
  return res.json({result});
});
