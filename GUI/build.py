from pathlib import Path
import json,shutil,subprocess
gui=Path(__file__).resolve().parent
root=gui.parent
cfg=json.loads((gui/'config.json').read_text())
name=cfg['name']
bundle=root/(name+'.app')/'Contents'
res=bundle/'Resources'
mac=bundle/'MacOS'
for path in [res,mac]:
    path.mkdir(parents=True,exist_ok=True)
info=dict(CFBundleExecutable='Desktop',CFBundleName=name,CFBundleDisplayName=name,
          CFBundleIdentifier='local.skydive.'+name.replace(' ','').lower(),
          CFBundlePackageType='APPL',CFBundleShortVersionString='0.2.0',CFBundleVersion='2',
          CFBundleIconFile='AppIcon.icns',NSHighResolutionCapable=True,CFBundleDevelopmentRegion='ru')
subprocess.run(['plutil','-convert','xml1','-o',bundle/'Info.plist','--','-'],input=json.dumps(info).encode(),check=True)
resources = ['GUI/test.js'] + cfg['files']
if name != 'Rewind Desktop':
    resources.extend(['GUI/bridge.py','GUI/actions.py'])
for relative in resources:
    path=root/relative
    dest=res/(path.name if path.parent==gui else relative)
    dest.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(path,dest)
template=(gui/'shell.html').read_text()
for k,v in cfg.items():
    if isinstance(v,str): template=template.replace('@@'+k,v)
template=template.replace('@@body',(gui/'page.html').read_text())
(res/'index.html').write_text(template)
subprocess.run(['swift',gui/'icon.swift',cfg['color'],cfg['pattern'],res/'AppIcon.icns'],check=True)
subprocess.run(['swiftc',gui/'main.swift','-o',mac/'Desktop'],check=True)
print(root/(name+'.app'))
