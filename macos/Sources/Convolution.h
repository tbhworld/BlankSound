// The first 256 coefficients are computed directly. For the remaining
// partitions we have a block of lookahead, so no dry-path delay is needed.
#if defined(__APPLE__) && !defined(BS_PORTABLE)
#define BS_ACCELERATE 1
#include <Accelerate/Accelerate.h>
#else
#include "PortableFFT.h"
#endif
enum { PART=256, FFT_N=2*PART, IR_MAX=65536 };
typedef struct {float re[FFT_N],im[FFT_N];} Spectrum;
typedef struct IR {
    FFTSetup fft;
    int partitions,offset,write,flush;
    float first[2][PART],line[2][FFT_N],tail[2][PART],carry[2][PART];
    Spectrum data[]; // [2 channels][IR + signal][partitions]
} IR;
static void disposeIR(IR *p){
    if(!p)return;
#if BS_ACCELERATE
    if(p->fft)vDSP_destroy_fftsetup(p->fft);
#else
    free(p->fft);
#endif
    free(p);
}
#if BS_ACCELERATE
static DSPSplitComplex split(Spectrum *s){return (DSPSplitComplex){s->re,s->im};}
static void transform(IR *p,Spectrum *s,FFTDirection dir){
    DSPSplitComplex z=split(s);
    vDSP_fft_zip(p->fft,&z,1,9,dir);
}
#else
static void transform(IR *p,Spectrum *s,FFTDirection dir){
    portableFFT(p->fft,s->re,s->im,dir);
}
#endif
static IR *makeIR(const float *pcm,int n){
    if(n<0||n>IR_MAX||(n&&!pcm))return NULL;
    int count=n? (n-1)/PART:0;
    IR *p=calloc(1,sizeof *p+4*count*sizeof(Spectrum));
    if(!p||!n)return p;
    double energy[2]={0};
    for(int i=0;i<2*n;i++){
        if(!isfinite(pcm[i])||fabs(pcm[i])>32){free(p);return NULL;}
        energy[i%2]+=pcm[i]*pcm[i];
    }
    double norm=sqrt(fmax(energy[0],energy[1]));
    if(norm<1e-7){free(p);return NULL;}
    p->partitions=count;
#if BS_ACCELERATE
    p->fft=vDSP_create_fftsetup(9,kFFTRadix2);
#else
    p->fft=createFFT();
#endif
    if(!p->fft){free(p);return NULL;}
    for(int c=0;c<2;c++){
        for(int i=0;i<PART&&i<n;i++)p->first[c][PART-1-i]=pcm[i*2+c]/norm;
        for(int k=0;k<count;k++){
            Spectrum *s=&p->data[c*count*2+k];
            for(int j=0;j<PART;j++){
                int i=(k+1)*PART+j;
                if(i<n)s->re[j]=pcm[i*2+c]/norm/FFT_N;
            }
            transform(p,s,FFT_FORWARD);
        }
    }
    return p;
}
static void irBlock(IR *p,int c){
    int n=p->partitions;
    Spectrum *kernel=p->data+c*n*2,*signal=kernel+n;
    Spectrum *in=&signal[p->write],sum={0};
    memcpy(in->re,p->line[c],PART*sizeof(float));
    memset(in->re+PART,0,PART*sizeof(float));memset(in->im,0,sizeof in->im);
    transform(p,in,FFT_FORWARD);
#if BS_ACCELERATE
    DSPSplitComplex total=split(&sum);
    for(int k=0;k<n;k++){
        DSPSplitComplex a=split(kernel+k),b=split(signal+((p->write+n-k)%n));
        vDSP_zvma(&a,1,&b,1,&total,1,&total,1,FFT_N);
    }
#else
    for(int k=0;k<n;k++){
        Spectrum *a=kernel+k,*b=signal+((p->write+n-k)%n);
        for(int j=0;j<FFT_N;j++){
            sum.re[j]+=a->re[j]*b->re[j]-a->im[j]*b->im[j];
            sum.im[j]+=a->im[j]*b->re[j]+a->re[j]*b->im[j];
        }
    }
#endif
    transform(p,&sum,FFT_INVERSE);
    for(int j=0;j<PART;j++){
        p->tail[c][j]=sum.re[j]+p->carry[c][j];
        p->carry[c][j]=sum.re[PART+j];
    }
}
static inline void convolve(IR *p,double pair[2],double mix){
    int i=p->offset;
    for(int c=0;c<2;c++){
        p->line[c][i]=p->line[c][PART+i]=(float)clip(pair[c],-32,32);
        float head=0;
#if BS_ACCELERATE
        vDSP_dotpr(p->line[c]+i+1,1,p->first[c],1,&head,PART);
#else
        for(int k=0;k<PART;k++)head+=p->line[c][i+1+k]*p->first[c][k];
#endif
        pair[c]+=mix*(head+p->tail[c][i]-pair[c]);
        if(i==PART-1 && p->partitions)irBlock(p,c);
    }
    p->offset=(i+1)%PART;
    if(!p->offset && p->partitions)p->write=(p->write+1)%p->partitions;
}
