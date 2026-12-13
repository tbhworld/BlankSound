#include <stdio.h>
#include <math.h>
#include <assert.h>
#include "../Sources/DSP.h"
int main(void) {
    Engine *e=bs_new(); assert(e);
    float samples[2*4800];
    for(int k=0;k<2;k++) {
        bs_prepare(e,48000); bs_set(e,5,k?-12:0);
        double total=0;
        for(int i=0;i<4800;i++){samples[2*i]=.4f*sinf(i*2*M_PI/48); samples[2*i+1]=0;}
        bs_process(e,samples,4800);
        for(int i=2400;i<4800;i++) {total+=pow(samples[i*2],2); assert(samples[i*2+1]==0);}
        double db=20*log10(sqrt(total/2400)*sqrt(2)/.4);
        printf("1 kHz %.2f dB\n",db);
        assert(fabs(db+(k?12:0))<.2);
        assert(bs_level(e,16)>bs_level(e,1));
    }
    for(int band=0;band<10;band++) bs_set(e,band,12);
    for(int j=0;j<20;j++) {
        for(int i=0;i<9600;i++) samples[i]=(float)cos(i*.22);
        bs_process(e,samples,4800);
        for(int i=0;i<9600;i++) assert(isfinite(samples[i]) && fabs(samples[i])<=1);
    }
    bs_free(e); puts("OK · stereo separation, level bounds, spectrum");
}
