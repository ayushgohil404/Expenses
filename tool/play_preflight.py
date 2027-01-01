"""Check local launch inputs without creating a bundle or printing secrets."""
from pathlib import Path
from xml.etree import ElementTree
import sys

root = Path(__file__).resolve().parents[1]
android = root / 'android'
manifest = root / 'build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml'
issues = []
if not manifest.exists():
    sys.exit("Run :app:processReleaseMainManifest in android first.")
doc = ElementTree.parse(manifest).getroot()
ns = '{http://schemas.android.com/apk/res/android}'
target = int(doc.find('uses-sdk').get(ns+'targetSdkVersion'))
print('Package', doc.get('package'), 'version', doc.get(ns+'versionName'), 'target', target)
if doc.get('package') != 'com.ayush.expenses' or target < 36:
    issues.append('Check package name and target SDK.')
if doc.find('application').get(ns+'debuggable') == 'true':
    issues.append('Release is debuggable.')
permissions = {node.get(ns+'name') for node in doc.findall('uses-permission')}
for name in ('com.android.vending.BILLING', 'android.permission.READ_SMS',
             'android.permission.READ_CONTACTS', 'android.permission.READ_MEDIA_IMAGES',
             'android.permission.MANAGE_EXTERNAL_STORAGE','android.permission.FOREGROUND_SERVICE',
             'android.permission.ACCESS_FINE_LOCATION','android.permission.SCHEDULE_EXACT_ALARM'):
    if name in permissions:
        issues.append('Unexpected free-launch permission ' + name)
if doc.find("queries/intent/data[@"+ns+"scheme='upi']") is not None:
    issues.append('Unexpected outbound payment query.')
props = android/'key.properties'
if not props.exists():
    issues.append('Configure upload signing in android/key.properties.')
else:
    entries = {}
    for line in props.read_text().splitlines():
        key, sep, value = line.partition('=')
        if sep:
            entries[key.strip()] = value.strip()
    if not all(entries.get(k) for k in ('storePassword','keyPassword','keyAlias','storeFile')):
        issues.append('Incomplete signing properties.')
    elif not (android/'app'/entries['storeFile']).is_file():
        issues.append('Configured upload keystore is missing.')
for page, marker in [('privacy','Groq'), ('account-deletion','Email a deletion request')]:
    if marker not in (root/'web'/page/'index.html').read_text():
        issues.append('Rebuild the '+page+' page.')
for problem in issues:
    print('BLOCKED', problem)
print('These checks do not establish Play eligibility, verify key ownership or test the live server.')
sys.exit(int(bool(issues)))
