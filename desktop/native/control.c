// One paired RFCOMM connection. stdin and stdout are raw Sony frames.
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <ws2bth.h>
#include <bluetoothapis.h>
#include <fcntl.h>
#include <io.h>
static SOCKET linkfd=INVALID_SOCKET;
static const GUID services[]={
  {0x96CC203E,0x5068,0x46AD,{0xB3,0x2D,0xE3,0x16,0xF5,0xE0,0x69,0xBA}},
  {0x956C7B26,0xD49A,0x4BA8,{0xB0,0x3F,0xB1,0x7D,0x39,0x3C,0xB6,0xE2}}
};
static int devices(void){
    BLUETOOTH_DEVICE_SEARCH_PARAMS p={0};
    p.dwSize=sizeof p;p.fReturnAuthenticated=TRUE;p.fReturnRemembered=TRUE;p.fReturnConnected=TRUE;
    BLUETOOTH_DEVICE_INFO it={0};it.dwSize=sizeof it;
    HBLUETOOTH_DEVICE_FIND h=BluetoothFindFirstDevice(&p,&it);
    if(!h)return 0;
    do{
        char name[1100]={0};unsigned char *b=it.Address.rgBytes;
        if(!WideCharToMultiByte(CP_UTF8,0,it.szName,-1,name,sizeof name,NULL,NULL))continue;
        for(int i=0;name[i];i++)if((unsigned char)name[i]<32)name[i]=' ';
        printf("Device %02X:%02X:%02X:%02X:%02X:%02X %s\n",b[5],b[4],b[3],b[2],b[1],b[0],name);
    }while(BluetoothFindNextDevice(h,&it));
    BluetoothFindDeviceClose(h);return 0;
}
static DWORD WINAPI receiver(LPVOID ctx)
#else
#include <unistd.h>
#include <sys/socket.h>
#include <pthread.h>
#include <signal.h>
static int linkfd=-1;
static void *receiver(void *ctx)
#endif
{
    char buf[2048];
    for(;;){
        int n=(int)recv(linkfd,buf,sizeof buf,0);
        if(n<=0||fwrite(buf,1,n,stdout)!=(size_t)n)_Exit(3);
    }
}
int main(int argc,char **argv){
#ifdef _WIN32
    if(argc==2 && !strcmp(argv[1],"list"))return devices();
#endif
    if(argc!=4)return 2;
    unsigned b[6];
    if(strlen(argv[1])!=17||sscanf(argv[1],"%2x:%2x:%2x:%2x:%2x:%2x",b,b+1,b+2,b+3,b+4,b+5)!=6)return 2;
    int family=atoi(argv[2]),channel=atoi(argv[3]);
    if((family!=1&&family!=2)||channel<0||channel>30)return 2;
    setvbuf(stdout,NULL,_IONBF,0);
#ifdef _WIN32
    _setmode(_fileno(stdin),_O_BINARY);_setmode(_fileno(stdout),_O_BINARY);
    WSADATA w;if(WSAStartup(MAKEWORD(2,2),&w))return 3;
    linkfd=socket(AF_BTH,SOCK_STREAM,BTHPROTO_RFCOMM);
    SOCKADDR_BTH addr={0};addr.addressFamily=AF_BTH;
    for(int i=0;i<6;i++)addr.btAddr=(addr.btAddr<<8)|b[i];
    if(channel)addr.port=channel;else addr.serviceClassId=services[family-1];
    if(linkfd==INVALID_SOCKET||connect(linkfd,(struct sockaddr*)&addr,sizeof addr))return 4;
    HANDLE h=CreateThread(NULL,0,receiver,NULL,0,NULL);if(!h)return 5;CloseHandle(h);
#else
    if(!channel)return 2;
    signal(SIGPIPE,SIG_IGN);
    struct {sa_family_t family;uint8_t device[6];uint8_t channel;} addr={0};
    addr.family=AF_BLUETOOTH;addr.channel=(uint8_t)channel;
    for(int i=0;i<6;i++)addr.device[i]=(uint8_t)b[5-i];
    linkfd=socket(AF_BLUETOOTH,SOCK_STREAM,3);
    if(linkfd<0||connect(linkfd,(struct sockaddr*)&addr,sizeof addr))return 4;
    pthread_t thread;if(pthread_create(&thread,NULL,receiver,NULL))return 5;pthread_detach(thread);
#endif
    fputs("ready\n",stderr);fflush(stderr);
    char buf[2048];
    for(;;){
#ifdef _WIN32
        int n=_read(0,buf,sizeof buf);
#else
        int n=(int)read(0,buf,sizeof buf);
#endif
        if(n<=0)break;
        for(int i=0;i<n;){
            int sent=(int)send(linkfd,buf+i,n-i,0);
            if(sent<=0)return 5;
            i+=sent;
        }
    }
    return 0;
}
