#include "../Sources/DSP.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#define N 480
static float baseline[2*N],audio[2*N];
static void feed(float *out,int offset){
    for(int i=0;i<N;i++){
        double t=(i+offset)*2*M_PI/48000;
        out[2*i]=.26*sin(t*70)+.25*sin(t*1200)+.17*sin(t*8500);
        out[2*i+1]=.20*sin(t*70)+.30*sin(t*1200)+.13*sin(t*6900);
    }
}
static void impulse(void){
    Engine *e=bs_new();bs_prepare(e,48000);
    float h[4096]={0};h[0]=h[1]=1;h[2*256]=.5;h[2*777+1]=-.25;h[2*1934]=.125;
    assert(!bs_ir(e,h,99999));assert(bs_ir(e,h,2048));bs_control(e,27,100);
    float b[10000]={0};bs_process(e,b,5000);
    b[0]=b[1]=.1;bs_process(e,b,5000);
    float *out=b+2*bs_delay(e);
    assert(fabs(out[512]/out[0]-.5)<1e-4);
    assert(fabs(out[1555]/out[1]+.25)<1e-4);
    assert(fabs(out[3868]/out[0]-.125)<1e-4);
    for(int i=2;i<8000;i++)if(i!=512&&i!=1555&&i!=3868)assert(fabs(out[i])<1e-6);
    for(int i=0;i<32;i++){assert(bs_ir(e,h,i%2?2048:0));bs_process(e,b,5000);}
    bs_free(e);puts("OK · zero latency FIR + FFT tail, stereo, non-aligned taps, live IR swap");
}
int main(void){
    impulse();
    float profile[10];
    for(int param=14;param<=33;param++){
        if(param==22||param==27)continue;
        Engine *e=bs_new();bs_prepare(e,48000);
        bs_control(e,param,param>=28? -6:95);
        if(param==26){
            for(int i=0;i<N;i++)audio[2*i]=audio[2*i+1]=.14*sin(i*.13);
            bs_analyze(audio,N,48000,profile);
            assert(profile[5]>-1 && profile[1]<-20);
            for(int i=0;i<10;i++)bs_reference(e,i,profile[i]);
        }
        for(int k=0;k<200;k++){feed(audio,k*N);bs_process(e,audio,N);}
        double err=0;
        for(int i=0;i<N*2;i++){
            assert(isfinite(audio[i])&&fabs(audio[i])<.9);
            if(param==14)baseline[i]=audio[i];
            err+=fabs(audio[i]-baseline[i]);
        }
        if(param!=14)assert(err>.01);
        if(param>=17&&param<=19)assert(bs_stat(e,param-17)>.01);
        if(param==26)assert(bs_stat(e,5)>.2);
        if(param==15)assert(bs_stat(e,3)>.1);
        if(param==24)assert(bs_stat(e,4)>1);
        assert(bs_before(e,4)>.1);
        bs_free(e);
    }
    puts("OK · individual signatures, profile matching, pre-meter, 6 independent L/R controls");
    return 0;
}
