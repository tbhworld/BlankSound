// Lock-free handoff. Only the producer allocates and reclaims IR objects.
// The render thread moves the previous kernel to the single reclaim slot.
int bs_ir(Engine *e,const float *pcm,int n){
    IR *p=makeIR(pcm,n);
    if(!p)return 0;
    disposeIR(atomic_exchange(&e->retired,NULL));
    disposeIR(atomic_exchange(&e->pending,p));
    return 1;
}
void bs_reference(Engine *e,int i,float v){
    if(i>=0&&i<10)atomic_store(&e->reference[i],isfinite(v)?clip(v,-90,0):-90);
}
float bs_stat(Engine *e,int i){return i>=0&&i<7?atomic_load(&e->stats[i]):0;}
float bs_before(Engine *e,int i){return i>=0&&i<30?atomic_load(&e->before[i]):0;}
// Identical reference and live detectors. Each band is relative to broadband RMS.
void bs_analyze(const float *pcm,int n,double rate,float *bands){
    if(!pcm||!bands||n<=0||rate<8000||rate>384000)return;
    Filter f[10]={0};
    double energy[10]={0},total=0;
    for(int i=0;i<10;i++)tune(f+i,PASS,freq[i],rate,0,1.41);
    for(int j=0;j<2*n;j++){
        double x=isfinite(pcm[j])?clip(pcm[j],-32,32):0;
        total+=x*x;
        for(int i=0;i<10;i++){
            double b=run(f+i,x,j%2);energy[i]+=b*b;
        }
    }
    for(int i=0;i<10;i++)bands[i]=total<1e-10?-100:clip(10*log10(energy[i]/total+1e-10),-90,0);
}
static void signaturePrepare(Engine *e){
    Render *r=&e->r;
    for(int i=0;i<30;i++){
        r->input[i]=r->bands[i];
        atomic_store(&e->before[i],0);
    }
    for(int i=0;i<10;i++){
        tune(r->analyzer+i,PASS,freq[i],r->rate,0,1.41);
        r->match[i].b0=1;
    }
    for(int i=0;i<6;i++)r->ear[i].b0=1;
    for(int i=0;i<7;i++)atomic_store(&e->stats[i],0);
    r->lowK=approach(1/(2*M_PI*180),r->rate);
    r->highK=approach(1/(2*M_PI*3400),r->rate);
    r->dampK=approach(1/(2*M_PI*4600),r->rate);
    r->midK=approach(1/(2*M_PI*330),r->rate);
    r->levelGain=1;
    for(int i=0;i<3;i++)r->multiGain[i]=1;
}
static void signatureControl(Engine *e,int count){
    Render *r=&e->r;
    double *v=r->control,dt=count/r->rate;
    if(atomic_load(&e->pending)&&!atomic_load(&e->retired)){
        r->irWet=ease(r->irWet,0,dt*40);
        if(!r->irWet){
            IR *incoming=atomic_exchange(&e->pending,NULL);
            atomic_store(&e->retired,e->ir); e->ir=incoming;
        }
    }else r->irWet=ease(r->irWet,v[IR_MIX]*.01,dt*25);
    r->impulse=e->ir;
    for(int i=0;i<6;i++)if(v[EAR+i]!=r->earDB[i]){
        static const double center[]={200,1400,6000};
        static const int shape[]={LOW,PEAK,HIGH};
        tune(&r->ear[i],shape[i%3],center[i%3],r->rate,v[EAR+i],.76);
        r->earDB[i]=v[EAR+i];
    }
    // Complementary three-band detector, linked across the stereo pair.
    double sum=1e-12+r->power[0]+r->power[1]+r->power[2];
    double overall=10*log10(sum);
    double maxCorrection=0;
    for(int i=0;i<3;i++){
        double d=10*log10(r->power[i]+1e-12);
        double threshold=(double[]){-22,-23,-29}[i];
        double reduction=clip((d-threshold)*.72,0,11)*.01*v[COMP_L+i];
        double offset=(double[]){-5,-3,-11}[i]-(d-overall);
        double target=clip(offset*.36,-3,2)*clip((overall+58)/20,0,1)*.01*v[ADAPT];
        r->contour[i]+=(target-r->contour[i])*(-expm1(-dt/(v[ADAPT]?.87:.05)));
        maxCorrection=fmax(maxCorrection,fabs(r->contour[i]));
        r->multiTarget[i]=amp(r->contour[i]-reduction);
        atomic_store(&e->stats[i],reduction);
    }
    atomic_store(&e->stats[3],maxCorrection);
    // Downward-only program levelling. Do not lift silence or quiet passages.
    double atten=clip(10*log10(r->dryPower+1e-10)+21,0,13)*.01*v[LEVEL];
    r->levelTarget=amp(-atten);
    atomic_store(&e->stats[4],-db(r->levelGain));
    if((r->matchCountdown-=count)<=0){
        r->matchCountdown=(int)(r->rate*.03);
        double delta=0;
        for(int i=0;i<10;i++){
            double ref=atomic_load(&e->reference[i]);
            double rel=10*log10((r->refPower[i]+1e-14)/(r->refPower[10]+1e-14));
            double g=(r->refPower[10]>1e-7 && ref> -60 && rel> -60)?
                clip(.58*(ref-rel),-4,4)*.01*v[MATCH]:0;
            r->matchDB[i]+=(g-r->matchDB[i])*(v[MATCH] ? .033:.45);
            if(fabs(r->matchDB[i])<.001)r->matchDB[i]=0;
            tune(&r->match[i],PEAK,freq[i],r->rate,r->matchDB[i],1.4);
            delta=fmax(delta,fabs(r->matchDB[i]));
        }
        r->matchDelta=delta; atomic_store(&e->stats[5],delta);
    }
    r->spaceLag=(int)(r->rate*.00051);
    // Discrete room selection is faded to zero before delay lengths change.
    int requested=(int)round(atomic_load(&e->param[SIZE]));
    r->roomMix=ease(r->roomMix,r->roomType==requested?v[ROOM]*.01:0,dt*32);
    if(!r->roomMix)r->roomType=requested;
    static const double seconds[3][4]={{.0091,.0129,.0171,.0203},{.0231,.0297,.0357,.0411},{.0343,.0427,.0511,.0617}};
    for(int i=0;i<4;i++)r->time[i]=(int)(r->rate*seconds[r->roomType][i]);
}
static inline void roomProcess(Render *r,double pair[2]){
    double *v=r->control,space=v[SPACE]*.01;
    int pos=r->roomPos;
    double diff=pair[0]-pair[1];
    // Frequency-dependent opposite-ear delay plus two lateral reflections.
    for(int c=0;c<2;c++){
        r->head[c]+=(pair[c]-r->head[c])*r->highK;
        r->shadow[c][pos%1024]=r->head[c];
    }
    if(space>0){
        int read=(pos+1024-r->spaceLag)%1024;
        for(int c=0;c<2;c++){
            double across=r->shadow[1-c][read];
            double lateral=r->shadow[c][(pos+1024-3*r->spaceLag)%1024];
            pair[c]+=space*(.34*across-.21*r->head[c]+.14*(c ? -diff:diff)+.10*lateral);

        }

    }
    // Four decorrelated recirculating delay lines with a unitary Hadamard matrix.
    double x[4];
    for(int i=0;i<4;i++){
        double tap=r->roomLine[i][(pos+ROOM_CAP-r->time[i])%ROOM_CAP];
        x[i]=r->damped[i]+=r->dampK*(tap-r->damped[i]);
    }
    double g=(.40+.15*r->roomType)*.5;
    double l=pair[0]*r->roomMix,h=pair[1]*r->roomMix;
    r->roomLine[0][pos]=l+g*(x[0]+x[1]+x[2]+x[3]);
    r->roomLine[1][pos]=h+g*(x[0]-x[1]+x[2]-x[3]);
    r->roomLine[2][pos]=h+g*(x[0]+x[1]-x[2]-x[3]);
    r->roomLine[3][pos]=-l+g*(x[0]-x[1]-x[2]+x[3]);
    pair[0]+=.32*(x[0]-x[3]+.45*x[1])*clip(r->roomMix*10,0,1);
    pair[1]+=.32*(x[1]+x[2]+.45*x[0])*clip(r->roomMix*10,0,1);
    r->roomPos=(pos+1)%ROOM_CAP;
}
static inline void signatureProcess(Render *r,double pair[2]){
    double *v=r->control,mid=.5*(pair[0]+pair[1]);
    r->mLow+=r->midK*(mid-r->mLow);r->mHigh+=r->dampK*(mid-r->mHigh);
    double voice=(r->mHigh-r->mLow)*v[VOICE]*.0065;
    double energy[3]={0};
    for(int i=0;i<3;i++)r->multiGain[i]+=r->attack*(r->multiTarget[i]-r->multiGain[i]);
    r->levelGain+=(r->levelTarget-r->levelGain)*(r->levelTarget<r->levelGain?r->tail:r->body*.12);
    for(int c=0;c<2;c++){
        double y=pair[c]+voice;
        r->low[c]+=r->lowK*(y-r->low[c]);r->top[c]+=r->highK*(y-r->top[c]);
        double parts[3]={r->low[c],r->top[c]-r->low[c],y-r->top[c]};
        for(int k=0;k<3;k++){
            energy[k]+=parts[k]*parts[k];
            y+=parts[k]*(r->multiGain[k]-1);
        }
        if(v[EXCITE]){
            double t=parts[1],harm=3*t-tanh(3*t);
            r->excLP[c]+=r->highK*(harm-r->excLP[c]);
            y-=v[EXCITE]*.002*(harm-r->excLP[c]);
        }
        if(v[WARM]){
            double sat=tanh(2.4*y+.13)-.12927258360605834;
            double ac=sat-r->dc[c];r->dc[c]+=(sat-r->dc[c])*r->lowK*.075;
            y+=(ac*.48-y-.18*parts[2])*v[WARM]*.008;
        }
        if(r->matchDelta)for(int i=0;i<10;i++)y=run(r->match+i,y,c);
        pair[c]=y*r->levelGain;
    }
    for(int i=0;i<3;i++){
        double d=energy[i]*.5-r->power[i];r->power[i]+=d*(d>0?r->tail:r->relax*0.45);
    }
    roomProcess(r,pair);
    IR *p=r->impulse;
    if(p && p->fft){
        if(r->irWet>0){
            p->flush=PART*(p->partitions+3);
            convolve(p,pair,r->irWet);
        }else if(p->flush){
            // Drain the FIR history, so a later re-enable cannot replay old audio.
            double silence[2]={0};
            convolve(p,silence,0);p->flush--;
        }
    }
    for(int c=0;c<2;c++)for(int i=3*c;i<3*c+3;i++)if(r->earDB[i])pair[c]=run(r->ear+i,pair[c],c);
}
