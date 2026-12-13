"""Exercise the desktop stdin protocol and file decoder on a silent miniaudio device."""
import math
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import wave

base = Path(__file__).resolve().parents[1]
src = base.parent / 'macos' / 'Sources'
header = Path(sys.argv[1]).resolve()

with tempfile.TemporaryDirectory() as name:
    temp = Path(name)
    for c in ('audio.c','device.c'):
        shutil.copy(base/'native'/c,temp)
    (temp/'device.h').write_text('#define MA_ENABLE_ONLY_SPECIFIC_BACKENDS\n#define MA_ENABLE_NULL\n')
    subprocess.run(['cc','-O2','-DBS_PORTABLE','-I',header,'-I',src,temp/'audio.c',temp/'device.c',
                    src/'DSP.c','-o',temp/'audio','-lm','-lpthread','-ldl'],check=True)
    file = temp/'проверка stereo.wav'
    with wave.open(str(file),'wb') as out:
        out.setparams((2,2,48000,0,'NONE',''))
        out.writeframes(b''.join(struct.pack('<hh',*[int(3000*math.sin(math.pi*i/24))]*2) for i in range(48000*4)))
    ctx=subprocess.Popen([temp/'audio'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
    def send(s):
        print(s,file=ctx.stdin,flush=True)
    def read(prefix):
        line=ctx.stdout.readline().strip()
        assert line.startswith(prefix),(prefix,line)
        return line.split(' ')
    try:
        read('ready')
        send('list')
        read('begin')
        read('out 0')
        read('listed')
        send('reference '+str(file))
        read('reference')
        send('ir '+str(file))
        read('ir')
        send('play 0 '+str(file))
        read('active 1 4.000')
        time.sleep(.25)
        send('meter')
        first=read('meter ')
        assert len(first)==65 and float(first[1])>0 and float(first[2])>-50,first
        send('pause 1')
        read('paused 1')
        send('seek 2')
        send('meter')
        assert float(read('meter ')[1])==2
        send('eq 5 6')
        send('direct 1')
        send('pause 0')
        read('paused 0')
        time.sleep(.2)
        send('meter')
        assert float(read('meter ')[1])>2
        send('stop')
        read('stopped')
        send('quit')
        assert ctx.wait(timeout=4)==0
        print('OK · WAV, reference, impulse, playback, spectrum, pause, seek, EQ, resume and stop')
    finally:
        if ctx.poll() is None:
            ctx.kill()
            ctx.wait()
