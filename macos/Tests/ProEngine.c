#include "../Sources/DSP.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdint.h>
static float x[2*480];
static double sine(int t,double hz){return sin(2*M_PI*t*hz/48000);}
static double power(Engine *e,double frequency,int side){
    double total=0;
    for(int k=0;k<110;k++){
        for(int i=0;i<480;i++){
            float v=.08*sine(k*480+i,frequency);
            x[i*2]=v;x[i*2+1]=side?-v:v;
        }
        bs_process(e,x,480);
        if(k>89)for(int i=0;i<480;i++){total+=x[2*i]*x[2*i];assert(fabs(x[2*i]+(side?1:-1)*x[2*i+1])<.00005);}
    }
    return 10*log10(total*2/(20*480*.08*.08));
}
static double testBand(int scope,int side){
    Engine *e=bs_new();bs_prepare(e,48000);bs_band(e,19,0,scope,1000,-8,2);
    double g=power(e,1000,side);
    bs_free(e);return g;
}
static double transient(int punch){
    Engine *e=bs_new();bs_prepare(e,48000);bs_control(e,11,punch);
    for(int i=0;i<20;i++){for(int j=0;j<960;j++)x[j]=0;bs_process(e,x,480);}
    for(int j=0;j<480;j++)x[j*2]=x[j*2+1]=.13*sine(j,500);
    bs_process(e,x,480);
    double p=0;for(int j=170;j<280;j++)p=fmax(p,fabs(x[j*2]));bs_free(e);return p;
}
// This waveform has samples of magnitude 0.8, but reconstructs at 1.131.
static void intersample(void){
    Engine *e=bs_new();bs_prepare(e,48000);
    double peak=0;
    for(int k=0;k<60;k++){
        for(int i=0;i<480;i++)x[2*i]=x[2*i+1]=(i%4<2?.8:-.8);
        bs_process(e,x,480);
        // Recover the amplitude of the quadrature pair independently.
        if(k>30)for(int i=0;i<479;i++)peak=fmax(peak,hypot(x[i*2],x[2*i+2]));
    }
    printf("12 kHz intersample test: %.3f dBTP input, %.3f dBTP out, %.3f meter\n",
           20*log10(sqrt(2)*.8),20*log10(peak),bs_peak(e));
    assert(peak<.891251 && peak>.83 && fabs(bs_peak(e)-20*log10(peak))<.08);
    bs_free(e);
}
static double relative(int sub,int sync,int sony){
    Engine *e=bs_new();bs_prepare(e,48000);
    bs_control(e,10,sub);bs_control(e,14,sync);bs_sony(e,0,6,sony);
    double a=0,b=0,c=0,d=0;
    for(int k=0;k<140;k++){
        for(int i=0;i<480;i++)x[i*2]=x[i*2+1]=.045*(sine(k*480+i,45)+sine(k*480+i,1500));
        bs_process(e,x,480);
        if(k<40)continue;
        for(int i=0;i<480;i++){
            int t=k*480+i;
            a+=sine(t,45)*x[i*2];b+=cos(2*M_PI*t*45/48000)*x[i*2];
            c+=sine(t,1500)*x[i*2];d+=cos(2*M_PI*t*1500/48000)*x[i*2];
        }
    }
    double v=10*log10((a*a+b*b)/(c*c+d*d));
    if(sync&&sony>0&&sub>0)assert(bs_compensation(e)>2);
    bs_free(e);return v;
}
int main(void){
    intersample();
    for(int ch=0;ch<3;ch++)for(int s=0;s<2;s++){
        double db=testBand(ch,s);
        assert(fabs(db+(ch==0||ch==s+1?8:0))<.1);
    }
    assert(fabs(bs_response(0,1000,8,2,1000,48000)-8)<.001);
    for(int t=1;t<=2;t++)assert(fabs(bs_response(t,1000,8,.7,1000,48000)-4)<.001);
    Engine *e=bs_new();bs_prepare(e,48000);bs_control(e,12,100);bs_control(e,13,7100);
    double sib=power(e,7100,0),meter=bs_deess(e);
    double voice=power(e,500,0);bs_free(e);
    assert(sib< -5 && meter>5 && voice>-.1);
    double plus=transient(70),minus=transient(-70);assert(plus>minus*1.35);
    double full=relative(100,0,8),guarded=relative(100,1,8);
    assert(full>5.5 && full-guarded>.6);
    assert(fabs(relative(0,1,8))<.02 && fabs(relative(100,1,-2)-full)<.05);
    printf("OK · stereo/M/S · sub %.2f dB, Sony-aware %.2f dB, de-ess %.2f dB, attack %.3f / %.3f\n",full,guarded,sib,plus,minus);
}
