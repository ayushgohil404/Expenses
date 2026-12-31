from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
root=Path(__file__).resolve().parents[1]
site=root/'hosting'
assert (site/'public/main.dart.js').is_file()
out=root/'build/Monetra-Vercel.zip'
with ZipFile(out,'w',compression=ZIP_DEFLATED) as archive:
 for entry in ['public','api','server','package.json','package-lock.json','vercel.json']:
  item=site/entry
  for file in (item.rglob('*') if item.is_dir() else [item]):
   if file.is_file() and not file.name.startswith('.') and not file.is_symlink():
    archive.write(file,file.relative_to(site))
 archive.write(root/'docs/VERCEL.md','README.md')
with ZipFile(out) as archive:
 assert not archive.testzip()
 assert all(f in archive.namelist() for f in ['public/index.html','public/privacy/index.html','public/terms/index.html','public/account-deletion/index.html','api/signup.js','api/ai.js','api/delete-account.js'])
 print(out, out.stat().st_size)
