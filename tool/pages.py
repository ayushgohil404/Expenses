from pathlib import Path
from html import escape
root=Path(__file__).resolve().parents[1]
pages={'support':'SUPPORT','privacy':'PRIVACY_POLICY','terms':'TERMS_AND_CONDITIONS','account-deletion':'ACCOUNT_DELETION'}
for route,file in pages.items():
 lines=(root/'docs'/f'{file}.md').read_text().splitlines()
 title=escape(lines[0][2:])
 parts=[]
 for line in lines[1:]:
  if not line.strip():continue
  tag='h2' if line.startswith('## ') else 'p'
  parts.append(f'<{tag}>'+escape(line.removeprefix('## ')).replace('ayushgohil7899@gmail.com','<a href="mailto:ayushgohil7899@gmail.com">ayushgohil7899@gmail.com</a>')+f'</{tag}>')
 action='<a class="button" href="mailto:ayushgohil7899@gmail.com?subject=Delete%20Monetra%20account">Email a deletion request</a>' if route=='account-deletion' else ''
 folder=root/'web'/route
 folder.mkdir(exist_ok=True)
 (folder/'index.html').write_text(f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title} · Monetra</title><link rel="icon" type="image/png" sizes="32x32" href="/icons/monetra-wallet-32.png"><link rel="stylesheet" href="/documents.css"></head>
<body><header><a href="/"><img width="38" height="38" src="/icons/Icon-192.png" alt="">Monetra</a><a href="/">Open app →</a></header>
<main><h1>{title}</h1>{parts[0]}{action}{''.join(parts[1:])}</main>
<footer><a href="/support/">Support</a><a href="/privacy/">Privacy</a><a href="/terms/">Terms</a><a href="/account-deletion/">Delete account</a></footer></body></html>''')
