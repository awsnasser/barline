# name=Barline
# supportedDevices=Barline
# A read-only FL Studio controller. Link the two virtual ports by number.
import arrangement
import device
import general
import mixer
import transport

_last = None
_counter = 0

def _packet():
    tempo = mixer.getCurrentTempo()
    bpm = round(tempo if tempo > 999 else tempo * 1000)
    ppq = int(general.getRecPPQ())
    start = int(arrangement.selectionStart())
    end = int(arrangement.selectionEnd())
    if start < 0 or end <= start:
        start = end = 0
    ppb = int(general.getRecPPB())
    pos = max(0, int(transport.getSongPos(2)))
    payload = "BL1,%d,%d,%d,%d,%d,%d,%d,%d" % (bpm, ppq, ppb, start, end, pos, int(transport.getLoopMode()), int(transport.isPlaying()))
    return bytes([240,125])+payload.encode("ascii")+bytes([247])

def OnIdle():
    global _last, _counter
    _counter += 1
    if _counter % 3 or not device.isAssigned():
        return
    msg = _packet()
    if msg != _last or _counter >= 30:
        device.midiOutSysex(msg)
        _counter = 0
        _last = msg

def OnInit():
    global _last, _counter
    _last = None
    _counter = 2

def OnMidiMsg(event):
    event.handled = True
