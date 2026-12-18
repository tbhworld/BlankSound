// Linux, Bluetooth Classic. Keep L2CAP packet boundaries intact on the byte
// stream back to Electron. Only the four listening modes are writable from stdin.
#include <errno.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <signal.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int send_packet(int fd,const uint8_t *packet,size_t len) {
    return send(fd,packet,len,0)==(ssize_t)len ? 0 : -1;
}

static int listen_pods(int fd,int commands,int events) {
    // AAP packet layout documented by LibrePods (see Notices.txt).
    const uint8_t hello[16]={0,0,4,0,1,0,2};
    const uint8_t capabilities[14]={4,0,4,0,0x4d,0,0xd7};
    const uint8_t subscribe[]={4,0,4,0,0x0f,0,0xff,0xff,0xff,0xff,0xff};
    struct pollfd fds[]={{fd,POLLIN,0},{commands,POLLIN,0}};
    int phase=0;
    if(send_packet(fd,hello,sizeof hello))return 4;
    for(;;) {
        // Some firmwares omit the capabilities reply.
        int n=poll(fds,2,phase==1 ? 600 : -1);
        if(n<0 && errno==EINTR)continue;
        if(n<0)return 5;
        if(!n) {
            if(send_packet(fd,subscribe,sizeof subscribe))return 5;
            phase=2;
            continue;
        }
        if(fds[0].revents&(POLLHUP|POLLERR|POLLNVAL))return 3;
        if(fds[1].revents&(POLLHUP|POLLERR|POLLNVAL))return 0;
        if(fds[0].revents&POLLIN) {
            uint8_t buf[4098], *p=buf+2;
            ssize_t len=recv(fd,p,sizeof buf-2,0);
            if(len<=0)return 3;
            if(phase==0 && len>=4 && !memcmp(p,"\1\0\4\0",4)) {
                if(send_packet(fd,capabilities,sizeof capabilities))return 5;
                phase=1;
                continue;
            }
            if(len<6 || memcmp(p,"\4\0\4\0",4))continue;
            // Some models start reporting state in lieu of a features ACK.
            // Prepare to accept commands before delivering that first report.
            if(phase==1 && (p[4]==0x2b || p[4]==4 || p[4]==9)) {
                if(send_packet(fd,subscribe,sizeof subscribe))return 5;
                phase=2;
            }
            if(phase==0)continue;
            if(p[4]!=4 && p[4]!=0x1d && !(p[4]==9 && len>=8 && (p[6]==13 || p[6]==0x34)))continue;
            buf[0]=(uint8_t)len;
            buf[1]=(uint8_t)(len>>8);
            for(ssize_t i=0;i<len+2;) {
                ssize_t sent=write(events,buf+i,len+2-i);
                if(sent<0 && errno==EINTR)continue;
                if(sent<=0)return 3;
                i+=sent;
            }
        }
        if(fds[1].revents&POLLIN) {
            uint8_t mode, packet[11]={4,0,4,0,9,0,13};
            if(read(commands,&mode,1)!=1)return 0;
            if(phase!=2 || mode<1 || mode>4)return 2;
            packet[7]=mode;
            if(send_packet(fd,packet,sizeof packet))return 5;
        }
    }
}

#ifndef PODS_TEST
int main(int argc,char **argv) {
    unsigned b[6];
    if(argc!=2 || strlen(argv[1])!=17 ||
       sscanf(argv[1],"%2x:%2x:%2x:%2x:%2x:%2x",b,b+1,b+2,b+3,b+4,b+5)!=6)return 2;
    signal(SIGPIPE,SIG_IGN);
    // Linux sockaddr_l2 ABI, BR/EDR. The packages target little-endian x86_64.
    struct {sa_family_t family;uint16_t psm;uint8_t address[6];uint16_t cid;uint8_t type;} a={0};
    a.family=AF_BLUETOOTH;
    a.psm=0x1001;
    for(int i=0;i<6;i++)a.address[i]=(uint8_t)b[5-i];
    int fd=socket(AF_BLUETOOTH,SOCK_SEQPACKET,0);
    if(fd<0 || connect(fd,(struct sockaddr*)&a,sizeof a))return 4;
    int result=listen_pods(fd,STDIN_FILENO,STDOUT_FILENO);
    close(fd);
    return result;
}
#endif
