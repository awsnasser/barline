import json,pathlib,os
P=pathlib.Path
deps={}
for file in json.load(open('Dist/metadata.json'))['inputs']:
    for f in P(file).resolve().parents:
        if f.parent.name=='node_modules' or f.parent.parent.name=='node_modules' and f.parent.name.startswith('@'):
            pkg=json.loads((f/'package.json').read_text())
            license=next((x for x in f.iterdir() if x.name.lower() in ('license','license.md','license.txt','licence','licence.md','licence.txt')),None)
            if not license: print('Review notice:',pkg['name'])
            deps[pkg['name']+' '+pkg['version']]=license.read_text() if license else pkg.get('license','')
            break
P('Dist/Notices.txt').write_text('\n\n'.join(name+'\n'+deps[name] for name in sorted(deps)))
os.remove('Dist/metadata.json')
