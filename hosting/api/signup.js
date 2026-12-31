const {randomInt,timingSafeEqual} = require('node:crypto');
const nodemailer = require('nodemailer');
const {services,digest,endpoint,reserve}=require('../server/common');

module.exports=endpoint(async(req,res)=>{
  const {action,code,password}=req.body||{};
  const email=typeof req.body?.email==='string' ? req.body.email.trim().toLowerCase() : '';
  if(!/^[^\s@<>,;:"]+@[^\s@<>,;:"]+\.[^\s@<>,;:"]+$/.test(email)||email.length>254||!['send','verify'].includes(action)) return res.status(400).end();
  const {db,auth}=services();
  const ref=db.collection('_signupCodes').doc(digest(email));
  if(action==='send'){
    const {SMTP_HOST,SMTP_PORT='587',SMTP_USER,SMTP_PASS}=process.env;
    if(!SMTP_HOST||!SMTP_USER||!SMTP_PASS) return res.status(503).end();
    const ip=req.headers['x-real-ip']||req.socket?.remoteAddress||'unknown';
    if(!await reserve(db,[
      ['mail-global',300,86400000],['mail-ip:'+ip,15,3600000],
      ['mail-hour:'+email,5,3600000],['mail-minute:'+email,1,60000]
    ])) return res.status(429).end();
    const otp=String(randomInt(100000,1000000));
    await ref.set({proof:digest(email+':'+otp),expires:Date.now()+600000,attempts:0});
    const transport=nodemailer.createTransport({host:SMTP_HOST,port:Number(SMTP_PORT),
      secure:SMTP_PORT==='465',requireTLS:true,auth:{user:SMTP_USER,pass:SMTP_PASS},
      connectionTimeout:10000,socketTimeout:15000});
    await transport.sendMail({
      from:'Monetra <ayushgohil7899@gmail.com>',to:{address:email,name:''},
      subject:'Verify your Monetra email',
      text:'Your Monetra signup code is '+otp+'. It expires in 10 minutes. Never share this code. If you did not request it, ignore this email.'
    });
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
