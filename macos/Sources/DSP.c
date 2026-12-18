#include "DSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

// The audio callback is the sole owner of all filter and delay state.
// Parameters and read-only meters cross the UI boundary as atomic floats.
enum { PEAK, LOW, HIGH, PASS, HIGHPASS };
enum { AUTO, BASS, WIDTH, CLARITY, DYNAMIC, CROSSFEED, LOUDNESS, MARGIN, DRY, VOLUME, SUB, PUNCH, ESS, ESSHZ, SYNC, ADAPT,EXCITE,COMP_L,COMP_M,COMP_H,SPACE,ROOM,SIZE,WARM,LEVEL,VOICE,MATCH,IR_MIX,EAR,NCONTROL=EAR+6 };
typedef struct IR IR;
enum { ROOM_CAP=32768, RING = 1024, NFX = 9, CENTER=12, TAPS=25 };
typedef struct { int kind; double hz, db, q; } Section;
#include "AutoEQ.h"
typedef struct { double a1,a2,b0,b1,b2,z1[2],z2[2]; } Filter;
static const double freq[10]={31,63,125,250,500,1000,2000,4000,8000,16000};
static const double detect[3]={255,3350,7250};
typedef struct {
    double rate, gain[10], control[NCONTROL], fxGain[NFX];
    Filter eq[10], automatic[10], fx[NFX], bands[30], detector[3], weighting[2][2];
    double energy[4], bassEnergy, bassLP[2], dryPower, wetPower, sideBass, sideLP, sideDelay[128];
    double trim[2],mix,sideCoeff,crossCoeff,bassCoeff,matchCoeff,wetCoeff;
    int sidePos,lag,write,delay,first,end;
    int queue[RING]; double demand[RING];
    double line[RING][2], limits[RING],limitSum,required,release,threshold;
    Filter parametric[20], sub, ess, guard[10];
    uint32_t key[20];
    double bandDB[20],subGain,essFreq,cut[10],cutHz[10],cutTarget[10];
    double fast, slow, sib, broad, duck, attack, tail, body, relax;
    double history[2][2][2*TAPS],kernel[3][TAPS];
    int countdown,cursor[2];
    Filter input[30],analyzer[10],match[10],ear[6];
    double earDB[6],refPower[11],matchDB[10],matchDelta,irWet;
    IR *impulse;
    int matchCountdown;
    double power[3],multiTarget[3],multiGain[3],contour[3],levelTarget,levelGain;
    double lowK,highK,dampK,midK,mLow,mHigh,low[2],top[2],excLP[2],dc[2];
    double head[2],shadow[2][1024],roomMix,damped[4],roomLine[4][ROOM_CAP];
    int roomPos,roomType,time[4],spaceLag;
} Render;
struct Engine {
    Render r;
    int model;
    IR *ir;
    _Atomic(IR *) pending,retired;
    _Atomic float before[30],stats[7],reference[10];
    _Atomic uint64_t settings[20];
    _Atomic int sonyCount,directEQ;
    _Atomic float sony[10],sibilance,compensation;
    _Atomic float target[10], param[NCONTROL], meter[30], reduction, peak, dynamic;
};
static inline double clip(double x,double lo,double hi) {return fmin(hi,fmax(lo,x));}
static inline double amp(double db) {return exp(db*0.11512925464970228);}
static inline double db(double x){return 20*log10(fmax(1e-8,x));}
static inline double ease(double a,double b,double speed) {return a+clip(b-a,-speed,speed);}
static inline double approach(double seconds,double rate){return -expm1(-1/(seconds*rate));}
static void tune(Filter *f,int kind,double hz,double rate,double gain,double q) {
    double w=2*M_PI*fmin(hz,rate*.46)/rate, a=amp(gain*.5), c=cos(w);
    double alpha=sin(w)/(2*q), u=2*sqrt(a)*alpha, plus=a+1, minus=a-1;
    double a0,a1,a2,b0,b1,b2;
    if(kind==LOW){
        b0=a*(plus-minus*c+u); b1=2*a*(minus-plus*c); b2=a*(plus-minus*c-u);
        a0=plus+minus*c+u; a1=-2*(minus+plus*c); a2=plus+minus*c-u;
    }else if(kind==HIGH){
        b0=a*(plus+minus*c+u); b1=-2*a*(minus+plus*c); b2=a*(plus+minus*c-u);
        a0=plus-minus*c+u; a1=2*(minus-plus*c); a2=plus-minus*c-u;
    }else{
        a0=1+alpha/a; a1=-2*c; a2=1-alpha/a;
        b0=1+alpha*a; b1=a1; b2=1-alpha*a;
        if(kind==PASS){b0=alpha;b1=0;b2=-alpha;}
        if(kind==HIGHPASS){b0=b2=(1+c)*.5;b1=-2*b0;}
    }
    f->a1=a1/a0; f->a2=a2/a0; f->b0=b0/a0; f->b1=b1/a0; f->b2=b2/a0;
}
static inline double run(Filter *f,double x,int ch){
    double y=f->b0*x+f->z1[ch];
    f->z1[ch]=f->b1*x-f->a1*y+f->z2[ch]; f->z2[ch]=f->b2*x-f->a2*y;
    return y;
}
#include "ProDSP.h"
#include "Convolution.h"
#include "Signature.h"
#include "Strips.h"
Engine *bs_new(void){
    Engine *e=calloc(1,sizeof *e);
    if(e){atomic_store(&e->param[ESSHZ],6900);atomic_store(&e->param[WIDTH],100);atomic_store(&e->param[MARGIN],1);atomic_store(&e->param[VOLUME],-1);}
    return e;
}
void bs_free(Engine *e){
    if(!e)return;
    disposeIR(e->ir);disposeIR(atomic_load(&e->pending));disposeIR(atomic_load(&e->retired));free(e);
}
void bs_model(Engine *e,int model){e->model=model>=1&&model<(int)(sizeof correction/sizeof correction[0])?model:0;}
void bs_set(Engine *e,int n,float v){
    if(n>=0 && n<10 && isfinite(v))atomic_store(&e->target[n],(float)clip(v,-12,12));
}
void bs_control(Engine *e,int n,float v){
    if(n<0||n>=NCONTROL||!isfinite(v))return;
    static const double lo[]={0,0,60,0,0,0,0,1,0,-1,0,-100,0,4500,0,0,0,0,0,0,0,0,0,0,0,-100,0,0,-6,-6,-6,-6,-6,-6},hi[]={100,100,150,100,100,100,100,6,1,1,100,100,100,10000,1,100,100,100,100,100,100,100,2,100,100,100,100,100,6,6,6,6,6,6};
    _Static_assert(sizeof lo/sizeof *lo==NCONTROL && sizeof hi/sizeof *hi==NCONTROL,"control count");
    atomic_store(&e->param[n],(float)clip(v,lo[n],hi[n]));
}
void bs_prepare(Engine *e,double rate){
    Render *r=&e->r;
    memset(r,0,sizeof *r);
    if(!isfinite(rate)||rate<8000||rate>300000)return;
    r->rate=rate; r->delay=(int)round(rate*.003);r->lag=(int)round(rate*.00025);
    tpPrepare(r);
    r->attack=approach(.0018,rate);r->tail=approach(.011,rate);r->body=approach(.052,rate);
    r->relax=approach(.068,rate);r->sub.b0=1;r->control[ESSHZ]=6900;
    r->release=approach(.095,rate);r->required=1;r->limitSum=r->delay+1;
    for(int i=0;i<RING;i++)r->limits[i]=1;
    r->trim[0]=r->trim[1]=1; r->control[WIDTH]=100;r->control[VOLUME]=-1;r->control[MARGIN]=1;
    r->matchCoeff=approach(.10,rate);r->wetCoeff=approach(.004,rate);
    r->sideCoeff=approach(1/(2*M_PI*165),rate);
    r->crossCoeff=approach(1/(2*M_PI*740),rate);
    r->bassCoeff=approach(1/(2*M_PI*115),rate);
    for(int i=0;i<10;i++){
        tune(r->eq+i,PEAK,freq[i],rate,0,1.41);
        r->automatic[i].b0=1;
    }
    for(int i=0;i<NFX;i++)r->fx[i].b0=1;
    for(int i=0;i<3;i++)tune(r->detector+i,PASS,detect[i],rate,0,1.85);
    for(int i=0;i<2;i++){
        tune(&r->weighting[i][0],HIGH,1682,rate,4,.707);
        tune(&r->weighting[i][1],HIGHPASS,38,rate,0,.5);
    }
    for(int i=0;i<30;i++){
        tune(r->bands+i,PASS,32*pow(500,i/29.),rate,0,3.5);
        atomic_store(&e->meter[i],0);
    }
    signaturePrepare(e);
    atomic_store(&e->reduction,0);atomic_store(&e->dynamic,0);atomic_store(&e->peak,-120);
}
// Advance at most every 64 frames, independent of the host buffer size.
static void controls(Engine *e,int count){
    Render *r=&e->r;
    double *v=r->control, dt=count/r->rate, oldAuto=v[AUTO];
    for(int i=0;i<NCONTROL;i++){
        double t=atomic_load_explicit(&e->param[i],memory_order_relaxed);
        if(i==VOLUME||i==DRY||i==SYNC)v[i]=t;
        else if(i==ESSHZ)v[i]=ease(v[i],t,56000*dt);
        else v[i]=ease(v[i],t,(i==MARGIN?50:i>=EAR?120:1900)*dt);
    }
    for(int i=0;i<10;i++){
        double g=ease(r->gain[i],atomic_load_explicit(&e->target[i],memory_order_relaxed),230*dt);
        if(g!=r->gain[i]){
            r->gain[i]=g;tune(r->eq+i,PEAK,freq[i],r->rate,g,1.41);
        }
        if(e->model && v[AUTO]!=oldAuto){
            const Section *s=&correction[e->model][i];
            tune(r->automatic+i,s->kind,s->hz,r->rate,s->db*v[AUTO]*.01,s->q);
        }
    }
    r->threshold=amp(-v[MARGIN]-.12);
    // Low-level contour uses both the program level and the actual volume when available.
    double quiet=clip((-db(sqrt(r->energy[0]))-13)/36,0,1);
    if(v[VOLUME]>=0)quiet=clip(.32*quiet+.86*(1-v[VOLUME]),0,1);
    double contour=v[LOUDNESS]*.01*quiet;
    double room=clip((-db(sqrt(r->bassEnergy))-5)/23,.10,1);
    double amount=v[DYNAMIC]*.01, deepest=0;
    double desired[NFX]={v[BASS]*.07*room,-v[CLARITY]*.021,v[CLARITY]*.024,
                         v[CLARITY]*.012,5.1*contour,2.4*contour,0,0,0};
    static const int kind[NFX]={LOW,PEAK,PEAK,HIGH,LOW,HIGH,PEAK,PEAK,PEAK};
    static const double hz[NFX]={104,320,2380,8200,155,7200,255,3350,7250};
    static const double q[NFX]={.74,.94,.87,.71,.71,.71,1.15,1.65,2.1};
    for(int i=0;i<3;i++){
        double prominence=10*log10((r->energy[i+1]+1e-12)/(r->energy[0]+1e-12));
        double gate=clip((10*log10(r->energy[i+1]+1e-12)+55)/26,0,1);
        desired[6+i]=-amount*gate*clip((prominence+(i==0?6:9))*.66,0,5);
    }
    for(int i=0;i<NFX;i++){
        double g=r->fxGain[i], diff=desired[i]-g;
        if(fabs(diff)>.0005){
            double tau=i>=6?(diff<0?.009:.18):(i==0?.055:.035);
            g+=diff*(-expm1(-dt/tau));
            if(fabs(g-desired[i])<.0005)g=desired[i];
            tune(r->fx+i,kind[i],hz[i],r->rate,g,q[i]);
            r->fxGain[i]=g;
        }
        if(i>=6)deepest=fmax(deepest,-g);
    }
    proControls(e,count);
    signatureControl(e,count);
    atomic_store_explicit(&e->dynamic,(float)deepest,memory_order_relaxed);
}
static inline double weighted(Render *r,int stream,int ch,double x){
    x=run(&r->weighting[stream][0],x,ch);return run(&r->weighting[stream][1],x,ch);
}
// Linked sample-peak limiter. Each peak holds its required gain over the full
// lookahead. Averaging this envelope ramps down before that sample reaches output.
static inline double limit(Render *r,double pair[2]){
    int pos=r->write, read=(pos+RING-r->delay)%RING;
    double peak=estimate(r,0,pair);
    double needed=peak>r->threshold?r->threshold/peak:1;
    // A monotonic queue preserves overlapping peaks of different heights.
    int expired=(read+RING-1)%RING;
    if(r->first!=r->end && r->queue[r->first]==expired)r->first=(r->first+1)%RING;
    while(r->first!=r->end){
        int prev=(r->end+RING-1)%RING;
        if(r->demand[r->queue[prev]]<needed)break;
        r->end=prev;
    }
    r->queue[r->end]=pos;r->end=(r->end+1)%RING;
    r->demand[pos]=needed;
    r->required=fmin(r->demand[r->queue[r->first]],r->required+(1-r->required)*r->release);
    r->limitSum+=r->required-r->limits[(read+RING-1)%RING];
    r->limits[pos]=r->required;
    double gain=clip(r->limitSum/(r->delay+1),0,1);
    for(int ch=0;ch<2;ch++){
        r->line[pos][ch]=pair[ch];
        pair[ch]=r->line[read][ch]*gain;
    }
    r->write=(pos+1)%RING;
    return gain;
}
void bs_process(Engine *e,float *p,int frames){
    if(!e||!p||e->r.rate<=0||frames<=0)return;
    Render *r=&e->r;
    double pre[30]={0},bars[30]={0},lr=0,ll=0,rr=0,top=0,minGain=1;
    for(int off=0;off<frames;off+=64){
        int count=frames-off<64?frames-off:64;
        controls(e,count);
        double ref[11]={0},energy[4]={0},bass=0,wetPower=0,dryPower=0;
        double dryTrim=1,wetTrim=1;
        if(r->dryPower>1e-8 && r->wetPower>1e-8){
            // Match by attenuating the louder path. Never normalize silence upward.
            double ratio=clip(sqrt(r->dryPower/r->wetPower),.125,8);
            wetTrim=fmin(1,ratio); dryTrim=fmin(1,1/ratio);
        }
        double width=r->control[WIDTH]*.01,cross=r->control[CROSSFEED]*.0040;
        for(int j=off;j<off+count;j++){
            double pair[2],orig[2];
            for(int ch=0;ch<2;ch++){
                double x=p[2*j+ch];
                if(!isfinite(x))x=0;
                orig[ch]=x=clip(x,-32,32);
                for(int i=0;i<30;i++){double b=run(r->input+i,x,ch);pre[i]+=b*b;}
                if(r->control[MATCH]){
                    for(int i=0;i<10;i++){double b=run(r->analyzer+i,x,ch);ref[i]+=b*b;}
                    ref[10]+=x*x;
                }
                for(int i=0;i<10;i++)x=run(r->automatic+i,x,ch);
                for(int i=0;i<10;i++)x=run(r->eq+i,x,ch);
                energy[0]+=x*x;
                r->bassLP[ch]+=(x-r->bassLP[ch])*r->bassCoeff;
                bass+=r->bassLP[ch]*r->bassLP[ch];
                for(int i=0;i<3;i++){
                    double y=run(r->detector+i,x,ch);energy[i+1]+=y*y;
                }
                for(int i=0;i<NFX;i++)x=run(r->fx+i,x,ch);
                pair[ch]=x;
            }
            proProcess(r,pair);
            // Widen above 165 Hz. Low-passed delayed crossfeed acts on the
            // difference channel, so centered sources and mono remain intact.
            double mid=.5*(pair[0]+pair[1]),side=.5*(pair[0]-pair[1]);
            r->sideBass+=r->sideCoeff*(side-r->sideBass);
            side+=(width-1)*(side-r->sideBass);
            r->sideLP+=r->crossCoeff*(side-r->sideLP);
            r->sideDelay[r->sidePos]=r->sideLP;
            side-=cross*(r->sideLP+r->sideDelay[(r->sidePos+128-r->lag)%128]);
            r->sidePos=(r->sidePos+1)%128;
            pair[0]=mid+side;pair[1]=mid-side;
            signatureProcess(r,pair);
            r->trim[0]+=r->matchCoeff*(dryTrim-r->trim[0]);
            r->trim[1]+=r->matchCoeff*(wetTrim-r->trim[1]);
            r->mix+=r->wetCoeff*(r->control[DRY]-r->mix);
            for(int ch=0;ch<2;ch++){
                double d=weighted(r,0,ch,orig[ch]),w=weighted(r,1,ch,pair[ch]);
                dryPower+=d*d;wetPower+=w*w;
                pair[ch]=pair[ch]*r->trim[1]*(1-r->mix)+orig[ch]*r->trim[0]*r->mix;
            }
            minGain=fmin(minGain,limit(r,pair));
            ll+=pair[0]*pair[0];rr+=pair[1]*pair[1];lr+=pair[0]*pair[1];
            top=fmax(top,estimate(r,1,pair));
            for(int ch=0;ch<2;ch++){
                double x=pair[ch];
                p[2*j+ch]=(float)x;top=fmax(top,fabs(x));
                for(int i=0;i<30;i++){double y=run(r->bands+i,x,ch);bars[i]+=y*y;}
            }
        }
        double dt=count/r->rate,scalar=.5/count;
        for(int i=0;i<4;i++){
            double x=energy[i]*scalar;
            r->energy[i]+=(x-r->energy[i])*(-expm1(-dt/(x>r->energy[i]?.018:.125)));
        }
        for(int i=0;i<11;i++)r->refPower[i]+=(ref[i]*scalar-r->refPower[i])*(-expm1(-dt/1.8));
        r->bassEnergy+=(bass*scalar-r->bassEnergy)*(-expm1(-dt/.094));
        double integrate=-expm1(-dt/.65);
        r->dryPower+=(dryPower*scalar-r->dryPower)*integrate;
        r->wetPower+=(wetPower*scalar-r->wetPower)*integrate;
    }
    double decay=exp(-frames/(r->rate*.17));
    for(int i=0;i<30;i++){
        double before=clip((10*log10(pre[i]/(2*frames)+1e-10)+67)/61,0,1);
        atomic_store(&e->before[i],(float)fmax(before,atomic_load(&e->before[i])*decay));
        double value=clip((10*log10(bars[i]/(2*frames)+1e-10)+67)/61,0,1);
        atomic_store(&e->meter[i],(float)fmax(value,atomic_load(&e->meter[i])*decay));
    }
    atomic_store(&e->stats[6],lr/sqrt(ll*rr+1e-15));
    atomic_store(&e->sibilance,(float)-db(1-r->duck));
    atomic_store(&e->reduction,(float)fmax(-db(minGain),atomic_load(&e->reduction)*decay));
    atomic_store(&e->peak,(float)fmax(db(top),atomic_load(&e->peak)-frames*30/r->rate));
}
float bs_level(Engine *e,int n){return n>=0&&n<30?atomic_load(&e->meter[n]):0;}
float bs_reduction(Engine *e){return atomic_load(&e->reduction);}
float bs_peak(Engine *e){return atomic_load(&e->peak);}
float bs_dynamic(Engine *e){return atomic_load(&e->dynamic);}
int bs_delay(Engine *e){return e->r.delay + CENTER;}
