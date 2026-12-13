// Measure center gain relative to a distant tone. This cancels loudness matching.
#include "../Sources/DSP.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
static double angle(int t,int hz) {return 2*M_PI*t*hz/48000;}
static double measure(int eq,int hz,int gain,int bypass) {
    Engine *e=bs_new();
    assert(e);
    bs_model(e,0);
    bs_control(e,8,bypass);
    bs_control(e,2,100);
    bs_prepare(e,48000);
    if(eq>=0)bs_set(e,eq,gain);
    else bs_band(e,0,0,0,hz,gain,1.4);
    int ref=hz<=500?8000:63;
    double a=0,b=0,c=0,d=0;
    for(int k=0;k<200;k++){
        float x[960];
        for(int i=0;i<480;i++){
            int t=k*480+i;
            x[2*i]=x[2*i+1]=.025*(sin(angle(t,hz))+sin(angle(t,ref)));
        }
        bs_process(e,x,480);
        if(k<100) continue;
        for(int i=0;i<480;i++){
            int t=k*480+i;
            a+=x[2*i]*cos(angle(t,hz));b+=x[2*i]*sin(angle(t,hz));
            c+=x[2*i]*cos(angle(t,ref));d+=x[2*i]*sin(angle(t,ref));
        }
    }
    bs_free(e);
    return 20*log10(hypot(a,b)/hypot(c,d));
}
int main(void){
    int hz[]={31,63,125,250,500,1000,2000,4000,8000,16000,1000};
    for(int i=0;i<11;i++){
        int id=i==10?-1:i;
        double up=measure(id,hz[i],6,0),down=measure(id,hz[i],-6,0),dry=measure(id,hz[i],6,1);
        printf("%s %d Hz boost %+.3f cut %+.3f bypass %+.3f dB\n",id<0?"PEQ":"EQ",hz[i],up,down,dry);
        assert(fabs(up-6)<.15 && fabs(down+6)<.15 && fabs(dry)<.02);
    }
}
