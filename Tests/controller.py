import sys,types,runpy
values = []
sys.modules['arrangement']=types.SimpleNamespace(selectionStart=lambda:1536,selectionEnd=lambda:4608)
sys.modules['device']=types.SimpleNamespace(isAssigned=lambda: True, midiOutSysex=values.append)
sys.modules['general']=types.SimpleNamespace(getRecPPQ=lambda:96,getRecPPB=lambda:384)
sys.modules['transport']=types.SimpleNamespace(getSongPos=lambda mode:1540,getLoopMode=lambda:1,isPlaying=lambda:0)
for tempo in [128.125,128125]:
    sys.modules['mixer']=types.SimpleNamespace(getCurrentTempo=lambda:tempo)
    mod=runpy.run_path('Controller/device_Barline.py')
    mod['OnInit']();mod['OnIdle']()
    assert values[-1]==b'\xf0\x7dBL1,128125,96,384,1536,4608,1540,1,0\xf7'
print('PASS 2 FL tempo formats, region, PPQ, SysEx')
