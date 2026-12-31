const { initializeApp, getApps, cert } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { createHmac } = require('node:crypto');

function services() {
  if (!getApps().length) {
    let account = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON.trim());
    // Accept JSON copied from an environment export as a quoted JSON string.
    if (typeof account === 'string') account = JSON.parse(account);
    if (typeof account.private_key === 'string') {
      account.private_key = account.private_key.replace(/\\n/g, '\n');
    }
    if (account.project_id !== 'expensestracker-8ec7e') throw Error('Wrong Firebase project');
    initializeApp({credential:cert(account)});
  }
  return {db:getFirestore(), auth:getAuth()};
}
function digest(value) {
  const key = process.env.MONETRA_SERVER_SECRET;
  if (!key || key.length < 32) throw Error('Missing server secret');
  return createHmac('sha256',key).update(value).digest('hex');
}
function endpoint(fn) {
  return async (req,res) => {
    res.setHeader('Cache-Control','no-store');
    if (req.method !== 'POST') return res.status(405).end();
    if (!req.headers['content-type']?.startsWith('application/json')) return res.status(415).end();
    try {
      return await fn(req,res);
    } catch {
      return res.status(503).json({error:'Service temporarily unavailable.'});
    }
  };
}
// Fixed windows reuse the same documents. Reserve all counters in one transaction.
async function reserve(db,limits,now=Date.now()) {
  return db.runTransaction(async tx=>{
    const refs=limits.map(([key])=>db.collection('_serverLimits').doc(digest(key)));
    const snapshots=await tx.getAll(...refs);
    const values=snapshots.map((snap,i)=>{
      const [,max,ms]=limits[i];
      const window=Math.floor(now/ms);
      const count=(snap.get('window')===window ? snap.get('count') : 0)+1;
      return count>max ? null : {window,count};
    });
    if(values.includes(null)) return false;
    refs.forEach((ref,i)=>tx.set(ref,values[i]));
    return true;
  });
}
module.exports={services,digest,endpoint,reserve};
