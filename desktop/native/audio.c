#include "device.h"
#include "miniaudio.h"
#include "DSP.h"
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>
#include <stdatomic.h>
#ifdef _WIN32
#include <windows.h>
#endif
#define RATE 48000
#define LIMIT 256
static ma_context ctx;
static ma_device dev;
static ma_decoder dec;
static ma_device_info ins[LIMIT],outs[LIMIT];
static int ni,no,playing,fileOpen,ready,model=5;
static Engine *engine;
static _Atomic int paused,ended;
static _Atomic unsigned long long position;
static ma_uint64 length;
static void render(ma_device *d,void *output,const void *input,ma_uint32 n){
    (void)d;
    float *out=output;
    if(fileOpen){
        ma_uint64 got=0;
        if(!atomic_load(&paused)&&!atomic_load(&ended)){
            ma_decoder_read_pcm_frames(&dec,out,n,&got);
            atomic_fetch_add(&position,got);
            if(got<n)atomic_store(&ended,1);
        }
        if(got<n)memset(out+got*2,0,sizeof(float)*2*(n-got));
    }else if(input)memcpy(out,input,sizeof(float)*2*n);
    else memset(out,0,sizeof(float)*2*n);
    bs_process(engine,out,(int)n);
}
static void stop(void){
    if(playing){ma_device_uninit(&dev);playing=0;}
    if(fileOpen){ma_decoder_uninit(&dec);fileOpen=0;}
    length=0;position=0;paused=ended=0;
}
static void hex(const char *s){
    while(*s)printf("%02x",(unsigned char)*s++);
}
#ifdef _WIN32
static int isCable(const char* name){
    return strstr(name,"CABLE") || strstr(name,"VB-Audio") || strstr(name,"VoiceMeeter") || strstr(name,"Virtual Audio Cable");
}
#endif
static void list(void){
    if(playing)return;
    if(!ready)ready=ma_context_init(NULL,0,NULL,&ctx)==MA_SUCCESS;
    ma_device_info *a=NULL,*b=NULL;ma_uint32 na=0,nb=0;
    ni=no=0;puts("begin");
    if(ready && ma_context_get_devices(&ctx,&a,&na,&b,&nb)==MA_SUCCESS){
        for(int i=0;i<na && no<LIMIT;i++){
            outs[no]=a[i];printf("out %d %d ",no++,a[i].isDefault);hex(a[i].name);puts("");
        }
        for(int i=0;i<nb && ni<LIMIT;i++){
            int accept=0;
#ifdef __linux__
            if(ctx.backend==ma_backend_pulseaudio && !strcmp(b[i].id.pulse,"blanksound_studio.monitor"))accept=1;
#elif defined(_WIN32)
            if(isCable(b[i].name))accept=1;
#endif
            if(accept){ins[ni]=b[i];printf("in %d 0 ",ni++);hex(b[i].name);puts("");}
        }
    }
    puts("listed");
}
static int decoder(const char *path,ma_decoder *target){
    ma_decoder_config cfg=ma_decoder_config_init(ma_format_f32,2,RATE);
    if(!path || !*path)return 0;
#ifdef _WIN32
    wchar_t file[32768];
    if(!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,file,32768))return 0;
    return ma_decoder_init_file_w(file,&cfg,target)==MA_SUCCESS;
#else
    return ma_decoder_init_file(path,&cfg,target)==MA_SUCCESS;
#endif
}
static void start(int output,int input,const char *path){
    stop();
    if(output<0||output>=no||input>=ni||input < -1){puts("error device");return;}
    if(input<0){
        if(!decoder(path,&dec)){puts("error decode");return;}
        fileOpen=1;ma_decoder_get_length_in_pcm_frames(&dec,&length);
    }else{
#ifdef _WIN32
        if(isCable(outs[output].name)){puts("error loop");return;}
#elif defined(__linux__)
        if(ctx.backend==ma_backend_pulseaudio){
            size_t n=strlen(outs[output].id.pulse);
            if(strncmp(ins[input].id.pulse,outs[output].id.pulse,n)==0 && !strcmp(ins[input].id.pulse+n,".monitor")){
                puts("error loop");return;
            }
        }
#endif
    }
    ma_device_config cfg=ma_device_config_init(fileOpen?ma_device_type_playback:ma_device_type_duplex);
    cfg.playback.pDeviceID=&outs[output].id;
    cfg.playback.format=ma_format_f32;cfg.playback.channels=2;
    if(!fileOpen){
        cfg.capture.pDeviceID=&ins[input].id;
        cfg.capture.format=ma_format_f32;cfg.capture.channels=2;
    }
    cfg.sampleRate=RATE;cfg.dataCallback=render;
    cfg.periodSizeInMilliseconds=15;
    bs_model(engine,model);bs_prepare(engine,RATE);
    if(ma_device_init(&ctx,&cfg,&dev)!=MA_SUCCESS){stop();puts("error device");return;}
    playing=1;
    if(ma_device_start(&dev)!=MA_SUCCESS){stop();puts("error device");return;}
    printf("active %d %.3f\n",fileOpen,(double)length/RATE);
}
static void profile(const char *path,int ir){
    ma_decoder file;
    if(!decoder(path,&file)){puts("error decode");return;}
    ma_uint64 total=0,n=0,cap=ir?65536:30*RATE;
    if(!ir && ma_decoder_get_length_in_pcm_frames(&file,&total)==MA_SUCCESS && total>cap)
        ma_decoder_seek_to_pcm_frame(&file,(total-cap)/2);
    float *pcm=calloc(cap*2,sizeof(float));
    if(pcm)ma_decoder_read_pcm_frames(&file,pcm,cap,&n);
    ma_decoder_uninit(&file);
    if(n && ir && bs_ir(engine,pcm,(int)n))puts("ir");
    else if(n && !ir){
        float bins[10];bs_analyze(pcm,(int)n,RATE,bins);
        int ok=0;for(int i=0;i<10;i++)if(bins[i]>-60)ok=1;
        if(ok){for(int i=0;i<10;i++)bs_reference(engine,i,bins[i]);puts("reference");}
        else puts("error decode");
    }else puts("error decode");
    free(pcm);
}
static void state(void){
    if(!playing)return;
    if(ended){stop();puts("ended");return;}
    if(!ma_device_is_started(&dev)){stop();puts("error device");return;}
    printf("meter %.3f %.2f %.2f %.2f",(double)position/RATE,bs_peak(engine),bs_reduction(engine),bs_dynamic(engine));
    for(int i=0;i<30;i++)printf(" %.3f",bs_level(engine,i));
    for(int i=0;i<30;i++)printf(" %.3f",bs_before(engine,i));
    puts("");
}
static int check(void){
    bs_model(engine,5);bs_control(engine,0,66);bs_control(engine,20,20);
    bs_prepare(engine,RATE);
    float signal[960];double sum=0;
    for(int k=0;k<50;k++){
        for(int j=0;j<480;j++)signal[j*2]=signal[j*2+1]=.2f*sin(2*M_PI*j/48.);
        bs_process(engine,signal,480);
        for(int j=0;j<960;j++){if(!isfinite(signal[j])||fabs(signal[j])>.9)return 2;sum+=fabs(signal[j]);}
    }
    if(sum<10)return 2;
    puts("OK DSP");return 0;
}
int main(int argc,char **argv){
    setvbuf(stdout,NULL,_IONBF,0);engine=bs_new();if(!engine)return 1;
    for(int i=0;i<10;i++)bs_reference(engine,i,-90);
    if(argc>1 && !strcmp(argv[1],"--test")){int r=check();bs_free(engine);return r;}
    static char line[131072];puts("ready");
    while(fgets(line,sizeof line,stdin)){
        line[strcspn(line,"\r\n")]=0;
        int a,b,c,d,e;float v,q;
        if(!strcmp(line,"quit"))break;
        else if(!strcmp(line,"list"))list();
        else if(!strcmp(line,"stop")){stop();puts("stopped");}
        else if(!strcmp(line,"meter"))state();
        else if(sscanf(line,"stream %d %d",&a,&b)==2 && b>=0)start(a,b,NULL);
        else if(sscanf(line,"play %d %n",&a,&b)==1)start(a,-1,line+b);
        else if(!strncmp(line,"ir ",3))profile(line+3,1);
        else if(!strncmp(line,"reference ",10))profile(line+10,0);
        else if(sscanf(line,"pause %d",&a)==1 && fileOpen){paused=!!a;printf("paused %d\n",paused);}
        else if(sscanf(line,"seek %f",&v)==1 && isfinite(v) && fileOpen && v>=0 && v*RATE<length){
            ma_device_stop(&dev);
            if(ma_decoder_seek_to_pcm_frame(&dec,(ma_uint64)(v*RATE))==MA_SUCCESS){position=v*RATE;ended=0;}
            if(ma_device_start(&dev)!=MA_SUCCESS){stop();puts("error device");}
        }else if(sscanf(line,"model %d",&a)==1&&!playing)model=a;
        else if(sscanf(line,"direct %d",&a)==1)bs_direct_eq(engine,a);
        else if(sscanf(line,"eq %d %f",&a,&v)==2)bs_set(engine,a,v);
        else if(sscanf(line,"set %d %f",&a,&v)==2)bs_control(engine,a,v);
        else if(sscanf(line,"sony %d %d %f",&a,&b,&v)==3)bs_sony(engine,a,b,v);
        else if(sscanf(line,"band %d %d %d %d %f %f",&a,&b,&c,&d,&v,&q)==6)bs_band(engine,a,b,c,d,v,q);
    }
    stop();if(ready)ma_context_uninit(&ctx);bs_free(engine);return 0;
}
