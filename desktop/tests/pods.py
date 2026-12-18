"""Run the Linux transport on local packet sockets, without Bluetooth hardware."""
import os
import select
import socket
import subprocess
import tempfile
from pathlib import Path


def expect_event(remote, process, data):
    remote.send(data)
    assert select.select([process.stdout], [], [], 2)[0], "no framed notification"
    assert process.stdout.read(2) == len(data).to_bytes(2, "little")
    assert process.stdout.read(len(data)) == data


def run(exe, with_ack, early_report=False):
    kind = socket.SOCK_SEQPACKET if os.uname().sysname == 'Linux' else socket.SOCK_DGRAM
    channel, remote = socket.socketpair(socket.AF_UNIX,kind)
    with channel, remote, subprocess.Popen([exe,str(channel.fileno())],
             pass_fds=(channel.fileno(),),stdin=subprocess.PIPE,stdout=subprocess.PIPE) as process:
        remote.settimeout(2)
        try:
            assert remote.recv(100)==bytes.fromhex('00000400010002000000000000000000')
            remote.send(bytes.fromhex('0100040001000200'))
            features=remote.recv(100)
            assert len(features)==14 and features.startswith(bytes.fromhex('040004004d00'))
            if with_ack:
                remote.send(bytes.fromhex('040004002b00'))
            elif early_report:
                expect_event(remote,process,bytes.fromhex('0400040009000d03000000'))
            assert remote.recv(100)==bytes.fromhex('040004000f00ffffffffff')
            remote.send(bytes.fromhex('0400040058001122'))
            expect_event(remote,process,bytes.fromhex('040004000400010401640201'))
            for target in [2,3,4,1]:
                process.stdin.write(bytes([target]))
                process.stdin.flush()
                packet=remote.recv(100)
                assert packet==bytes.fromhex('0400040009000d')+bytes([target,0,0,0])
                expect_event(remote,process,packet)
            if with_ack:
                process.stdin.write(b'\x05')
                process.stdin.flush()
            else:
                process.stdin.close()
            assert process.wait(timeout=2)==(2 if with_ack else 0)
        finally:
            if process.poll() is None:
                process.kill()


with tempfile.TemporaryDirectory() as folder:
    exe=Path(folder)/"transport"
    source=Path(__file__).resolve().parents[1]/"native"
    wrapper='#define PODS_TEST\n#include "pods.c"\n#include <stdlib.h>\nint main(int argc,char **argv){return argc==2 ? listen_pods(atoi(argv[1]),0,1):1;}\n'
    subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror','-I',source,'-x','c','-','-o',exe],
                   text=True,input=wrapper,check=True)
    run(exe,True)
    run(exe,False)
    run(exe,False,early_report=True)
print("OK · AAP handshake, subscription, framing, mode requests, input validation and EOF")
