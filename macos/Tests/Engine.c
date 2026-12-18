#include "../Sources/DSP.h"
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
static float audio[2*4096];
static double wave(int t,double hz,double sr){return sin(2*M_PI*t*hz/sr);}
static uint32_t seed=12;
static float noise(void){seed=1664525*seed+1013904223;return (int32_t)seed/2147483648.f;}
// Relative transfer at two frequencies, independent of automatic overall trim.
static double compare(int model,int param,int value,double hz,double ref,double gain,int volume,int dry){
    Engine *e=bs_new();bs_model(e,model);bs_control(e,param,value);bs_control(e,8,dry);bs_control(e,9,volume);
    bs_prepare(e,48000);
    double a=0,b=0,c=0,d=0;
    for(int k=0;k<200;k++){
        for(int i=0;i<480;i++){
            int t=k*480+i;
            audio[2*i]=audio[2*i+1]=gain*(wave(t,hz,48000)+wave(t,ref,48000));
        }
        bs_process(e,audio,480);
        if(k<100)continue;
        for(int i=0;i<480;i++){
            int t=k*480+i;
            double x=audio[2*i];assert(fabs(x-audio[2*i+1])<.0000001);
            a+=x*wave(t,hz,48000);b+=x*cos(2*M_PI*t*hz/48000);
            c+=x*wave(t,ref,48000);d+=x*cos(2*M_PI*t*ref/48000);
        }
    }
    double response=10*log10((a*a+b*b)/(c*c+d*d));
    if(param==4)assert(bs_dynamic(e)>1);
    bs_free(e);return response;
}
static void spatial(int param,int value){
    Engine *e=bs_new();bs_control(e,param,value);bs_prepare(e,48000);
    double xy=0,xx=0;
    for(int k=0;k<50;k++){
        for(int i=0;i<480;i++){
            audio[2*i]=.25*wave(k*480+i,param==5?150:2300,48000);audio[2*i+1]=0;
        }
        bs_process(e,audio,480);
        if(k>20)for(int i=0;i<480;i++){xy+=audio[2*i]*audio[2*i+1];xx+=audio[2*i]*audio[2*i];}
    }
    if(param==5)assert(xy/xx>.2);else assert(xy/xx<-.08);
    bs_free(e);
}
static void stress(int rate){
    Engine *e=bs_new();bs_model(e,5);bs_prepare(e,rate);
    assert(bs_delay(e)==(int)round(rate*.003)+12);
    float largest=0,limiting=0;
    for(int k=0;k<180;k++){
        int n=(int[]){1,2,47,63,64,127,256,512,1025,4096}[k%10];
        for(int i=0;i<10;i++)bs_set(e,i,k%12<8?12:-12);
        for(int i=0;i<7;i++)bs_control(e,i,i==2?150:100);
        for(int i=0;i<2*n;i++)audio[i]=noise()*((k%4==0)?5:.4f);
        if(k%2==0){audio[0]=INFINITY;audio[1]=NAN;}
        bs_process(e,audio,n);
        for(int i=0;i<2*n;i++){
            float v=fabsf(audio[i]);assert(isfinite(v));if(v>largest)largest=v;
        }
        limiting=fmaxf(limiting,bs_reduction(e));
    }
    printf("%d Hz ceiling %.4f dBFS, max reduction %.1f dB\n",rate,20*log10(largest),limiting);
    assert(limiting>5 && largest<.891253 && largest>.3);
    bs_free(e);
}
int main(void){
    double quiet=compare(0,1,100,45,1000,.025,-1,0),hot=compare(0,1,100,45,1000,.36,-1,0);
    double lowVol=compare(0,6,100,45,1000,.1,0,0),highVol=compare(0,6,100,45,1000,.1,1,0);
    double presence=compare(0,3,100,2400,320,.1,-1,0);
    double dynamic=compare(0,4,100,3350,1000,.2,-1,0);
    printf("bass %.2f / %.2f dB, loudness %.2f / %.2f dB, clarity %.2f dB, adaptive %.2f dB\n",quiet,hot,lowVol,highVol,presence,dynamic);
    assert(quiet>hot+2 && lowVol>highVol+2 && presence>3 && dynamic< -1.5);
    for(int i=1;i<=14;i++){
        double x=compare(i,0,100,173,2448,.05,-1,0);
        printf("AutoEQ %d 173/2448 Hz %.2f dB\n",i,x);assert(fabs(x)>0.2);
    }
    assert(fabs(compare(5,0,100,173,2448,.05,-1,1))<.01);
    assert(fabs(compare(0,0,100,173,2448,.05,-1,0))<.01);
    spatial(2,135);spatial(5,90);
    for(int i=0;i<4;i++)stress((int[]){44100,48000,96000,192000}[i]);
    puts("OK · effects, mono, stereo, bypass, AutoEQ, peak protection, irregular buffers");
}
