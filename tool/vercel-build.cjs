// Vercel builds the deployment from a checked-in Flutter JS release plus public assets.
// Never serve the repository root or copy .env, Firebase Admin keys, or server source.
const fs = require('node:fs');
const path = require('node:path');
const out = path.resolve('dist');
fs.mkdirSync(out,{recursive:true});
function copy(src,dst) {
  fs.cpSync(src,path.join(out,dst),{recursive:true,filter:p=>!path.basename(p).startsWith('.')});
}
copy('web','.');
copy('hosting/runtime','.');
copy('assets/images','assets/assets/images');
for(const doc of ['PRIVACY_POLICY','TERMS_AND_CONDITIONS','USER_GUIDE']){
  copy('docs/'+doc+'.md','assets/docs/'+doc+'.md');
}
for(const file of ['index.html','flutter_bootstrap.js','main.dart.js','assets/AssetManifest.bin.json','support/index.html','privacy/index.html','terms/index.html','account-deletion/index.html']) {
  fs.accessSync(path.join(out,file));
}
if(fs.readFileSync(path.join(out,'index.html'),'utf8').includes('$FLUTTER_BASE_HREF')) throw Error('Missing built Flutter index');
