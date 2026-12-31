const {services,endpoint}=require('../server/common');

module.exports=endpoint(async(req,res)=>{
  const token=req.headers.authorization?.match(/^Bearer (.+)$/)?.[1];
  if(!token||req.body?.confirm!==true) return res.status(400).end();
  const {auth,db}=services();
  let user;
  try {user=await auth.verifyIdToken(token,true);} catch {return res.status(401).end();}
  if(!user.auth_time || Date.now()/1000-user.auth_time>300) return res.status(401).end();
  const uid=user.uid;
  const users=db.collection('users');
  const queries=[
    db.collection('expenses').where('participantIds','==',[uid]),
    db.collection('friendLinks').where('uids','array-contains',uid),
    db.collection('usernames').where('uid','==',uid),
    db.collection('emailLookup').where('uid','==',uid),
    users.where('friendUids','array-contains',uid)
  ];
  for(const query of queries){
    while(true){
      const page=await query.limit(200).get();
      if(page.empty) break;
      const batch=db.batch();
      for(const doc of page.docs){
        if(doc.ref.parent.id==='users'){
          const {FieldValue}=require('firebase-admin/firestore');
          batch.update(doc.ref,{friendUids:FieldValue.arrayRemove(uid)});
        } else batch.delete(doc.ref,{lastUpdateTime:doc.updateTime});
      }
      await batch.commit();
    }
  }
  await db.collection('users_public').doc(uid).delete();
  await db.recursiveDelete(users.doc(uid));
  await auth.deleteUser(uid);
  return res.json({ok:true});
});
