const {randomInt,timingSafeEqual} = require('node:crypto');
const {sendCode,mailConfigured}=require('../server/mail');
const {services,digest,endpoint,reserve}=require('../server/common');

let health;
async function checkDelivery(){
  try {
    await services().db.collection('_serverLimits').doc('healthcheck').get();
  } catch {return 'database';}
  try {
    await sendCode('check@example.invalid','123456',true);
  } catch(e) {return [401,403].includes(e.status)?'provider-authorization':'provider';}
  return null;
}
module.exports=endpoint(async(req,res)=>{
  const {action,code,password}=req.body||{};
  // A local configuration check only. No user data, mail or database calls.
  if(action==='ready'){
    try { services(); } catch { return res.status(503).json({error:'account-service'}); }
    try { digest('ready'); } catch { return res.status(503).json({error:'verification-service'}); }
    if(!mailConfigured()) return res.status(503).json({error:'delivery-service'});
    if(process.env.BREVO_API_KEY){
      health ??= checkDelivery();
      const error=await health;
      if(error) return res.status(503).json({error});
    }
    return res.json({ok:true});
  }
  const email=typeof req.body?.email==='string' ? req.body.email.trim().toLowerCase() : '';
  if(!/^[^\s@<>,;:"]+@[^\s@<>,;:"]+\.[^\s@<>,;:"]+$/.test(email)||email.length>254||!['send','verify'].includes(action)) return res.status(400).end();
  const {db,auth}=services();
  const ref=db.collection('_signupCodes').doc(digest(email));
  if(action==='send'){
    if(!mailConfigured()) return res.status(503).end();
    const ip=req.headers['x-real-ip']||req.socket?.remoteAddress||'unknown';
    if(!await reserve(db,[
      ['mail-global',300,86400000],['mail-ip:'+ip,15,3600000],
      ['mail-hour:'+email,5,3600000],['mail-minute:'+email,1,60000]
    ])) return res.status(429).end();
    const otp=String(randomInt(100000,1000000));
    const proof=digest(email+':'+otp);
    await ref.set({proof,expires:Date.now()+600000,attempts:0});
    try {
      await sendCode(email,otp);
    } catch {
      // A delayed failure must not invalidate a newer resend.
      await db.runTransaction(async tx=>{
        if ((await tx.get(ref)).data()?.proof===proof) tx.delete(ref);
      });
      return res.status(502).json({error:'delivery-failed'});
    }
    return res.json({ok:true});
  }
  if(typeof code!=='string'||!/^\d{6}$/.test(code)||typeof password!=='string'||password.length<8||password.length>128) return res.status(400).end();
  const ok=await db.runTransaction(async tx=>{
    const record=(await tx.get(ref)).data();
    if(!record||record.expires<=Date.now()||record.attempts>=5) return false;
    const match=timingSafeEqual(Buffer.from(record.proof),Buffer.from(digest(email+':'+code)));
    if(match||record.attempts===4) tx.delete(ref);
    else tx.update(ref,{attempts:record.attempts+1});
    return match;
  });
  if(!ok) return res.status(401).end();
  try { await auth.createUser({email,password,emailVerified:true}); }
  catch(e) {
    if(e.code==='auth/email-already-exists') return res.status(409).end();
    if(e.code==='auth/invalid-password'||e.code==='auth/password-does-not-meet-requirements') return res.status(422).end();
    throw e;
  }
  return res.json({ok:true});
});
