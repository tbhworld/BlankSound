// Included by DSP.c after the biquad primitives. All storage belongs to Render.
// Four-fold band-limited peak estimation, with an exact center phase and
// three fractional Blackman-windowed sinc phases. The gain computer sees the
// time-aligned original sample plus the intersample peaks surrounding it.
static void tpPrepare(Render *r){
    for(int phase=0;phase<3;phase++){
        double sum=0;
        for(int i=0;i<TAPS;i++){
            double x=i-CENTER+(phase+1)*.25;
            double w=.42+.5*cos(M_PI*x/(CENTER+1))+.08*cos(2*M_PI*x/(CENTER+1));
            sum+=r->kernel[phase][i]=sin(M_PI*x)/(M_PI*x)*w;
        }
        for(int i=0;i<TAPS;i++)r->kernel[phase][i]/=sum;
    }
}
static inline double estimate(Render *r,int stream,double pair[2]){
    int k=r->cursor[stream],next=(k+1)%TAPS;
    double peak=0;
    for(int ch=0;ch<2;ch++){
        double *samples=r->history[stream][ch];
        samples[k]=samples[k+TAPS]=pair[ch];
        double *s=samples+next;
        if(!stream)pair[ch]=s[CENTER];
        peak=fmax(peak,fabs(s[CENTER]));
        double a=0,b=0,c=0;
        for(int i=0;i<TAPS;i++){
            a+=s[i]*r->kernel[0][i];b+=s[i]*r->kernel[1][i];c+=s[i]*r->kernel[2][i];
        }
        peak=fmax(peak,fmax(fabs(a),fmax(fabs(b),fabs(c))));
    }
    r->cursor[stream]=next;
    return peak;
}
// Pack an entire user filter atomically, including routing. A shape, routing
// or center-frequency change fades the previous filter out before retuning.
void bs_band(Engine *e,int i,int kind,int scope,int hz,float gain,float q){
    if(i<0||i>=20||!isfinite(gain)||!isfinite(q))return;
    uint64_t value=0;
    if(hz>=20&&hz<=20000&&kind>=0&&kind<=2&&scope>=0&&scope<=2){
        value=(uint64_t)hz|((uint64_t)kind<<16)|((uint64_t)scope<<18)|
            ((uint64_t)lround(clip(q,.2,10)*100)<<20)|((uint64_t)lround(120+10*clip(gain,-12,12))<<32);
    }
    atomic_store(&e->settings[i],value);
}
void bs_direct_eq(Engine *e,int enabled){
    atomic_store(&e->directEQ,enabled!=0);
}
void bs_sony(Engine *e,int i,int count,float gain){
    if(i<0||i>=10)return;
    atomic_store(&e->sony[i],isfinite(gain)&&i<count ? clip(gain,0,10):0);
    atomic_store(&e->sonyCount,count==6 || count==10 ? count:0);
}
static double response(const Filter *f,double c,double s){
    double re=(f->b0+f->b2)*c+f->b1,im=(f->b0-f->b2)*s;
    double dre=(1+f->a2)*c+f->a1,dim=(1-f->a2)*s;
    return 10*log10(fmax(1e-18,(re*re+im*im)/(dre*dre+dim*dim+1e-30)));
}
float bs_response(int kind,double hz,double gain,double q,double frequency,double rate){
    if(rate<8000 || hz<20 || q<.2) return 0;
    Filter f={0};tune(&f,kind,hz,rate,gain,q);
    double angle=2*M_PI*frequency/rate;
    return (float)response(&f,cos(angle),sin(angle));
}
static void proControls(Engine *e,int n){
    Render *r=&e->r;
    double dt=n/r->rate;
    for(int i=0;i<20;i++){
        uint64_t v=atomic_load_explicit(&e->settings[i],memory_order_relaxed);
        uint32_t key=(uint32_t)v;
        double target=key ? ((int)(v>>32)-120)*.1:0;
        if(key!=r->key[i]){
            if(r->bandDB[i]!=0)target=0;
            else{
                r->key[i]=key;
                r->parametric[i]=(Filter){.b0=1};
            }
        }
        key=r->key[i];
        if(!key||r->bandDB[i]==target)continue;
        r->bandDB[i]=ease(r->bandDB[i],target,530*dt);
        if(fabs(r->bandDB[i]-target)<1e-8)r->bandDB[i]=target;
        tune(r->parametric+i,(key>>16)&3,key&65535,r->rate,r->bandDB[i],(key>>20)*.01);
        if(!r->bandDB[i])r->parametric[i]=(Filter){.b0=1};
    }
    double sub=6*r->control[SUB]*.01;
    if(r->subGain!=sub){r->subGain=sub;tune(&r->sub,PEAK,41,r->rate,sub,.96);}
    if(r->essFreq!=r->control[ESSHZ]){
        r->essFreq=r->control[ESSHZ];tune(&r->ess,PASS,r->essFreq,r->rate,0,1.52);
    }
    // Approximate overlap only where both the headset and the software
    // are boosting. Never invert the manufacturer's proprietary curve.
    r->countdown-=n;
    if(r->countdown<=0){
        r->countdown=(int)(r->rate/25);
        int count=atomic_load_explicit(&e->sonyCount,memory_order_relaxed);
        double maximum=0;
        int direct=atomic_load_explicit(&e->directEQ,memory_order_relaxed);
        static const double xm[6]={70,400,1000,2500,6300,16000};
        for(int i=0;i<10;i++){
            double hz=count==6&&i<6?xm[i]:freq[i];
            double plus=atomic_load_explicit(&e->sony[i],memory_order_relaxed);
            double cut=0;
            if(plus>0 && r->control[SYNC]>.5 && i<count){
                double a=2*M_PI*hz/r->rate,c=cos(a),s=sin(a);
                double software=response(&r->sub,c,s);
                for(int j=0;j<10;j++){
                    software+=response(r->automatic+j,c,s);
                    if(!direct)software+=response(r->eq+j,c,s);
                }
                for(int j=0;j<6;j++)software+=response(r->fx+j,c,s);
                for(int j=0;j<20;j++)if(r->bandDB[j]!=0 && ((r->key[j]>>18)&3)==0)software+=response(r->parametric+j,c,s);
                cut=fmin(5,fmin(plus,fmax(0,software)));
                maximum=fmax(maximum,cut);
            }
            r->cutTarget[i]=-cut;
            r->cutHz[i]=hz;
        }
        atomic_store_explicit(&e->compensation,maximum,memory_order_relaxed);
    }
    for(int i=0;i<10;i++){
        if(r->cutTarget[i]!=r->cut[i]){
            r->cut[i]=ease(r->cut[i],r->cutTarget[i],dt*35);
            tune(&r->guard[i],PEAK,r->cutHz[i],r->rate,r->cut[i],1.45);
        }
    }
}
static inline void proProcess(Render *r,double pair[2]){
    double mid=.5*(pair[0]+pair[1]),side=.5*(pair[0]-pair[1]);
    // A stereo linear filter is equivalent to identical M and S filters.
    for(int i=0;i<20;i++){
        if(!r->bandDB[i])continue;
        int scope=(r->key[i]>>18)&3;
        if(scope!=2)mid=run(r->parametric+i,mid,0);
        if(scope!=1)side=run(r->parametric+i,side,1);
    }
    pair[0]=mid+side;pair[1]=mid-side;
    double hiss[2],sum=0,hs=0;
    for(int c=0;c<2;c++){
        double x=run(&r->sub,pair[c],c);
        for(int i=0;i<10;i++)if(r->cut[i]!=0)x=run(&r->guard[i],x,c);
        hiss[c]=run(&r->ess,x,c);hs+=hiss[c]*hiss[c];sum+=x*x;
        pair[c]=x;
    }
    sum*=.5;hs*=.5;
    r->fast+=(sum-r->fast)*(sum>r->fast?r->attack:r->tail);
    r->slow+=(sum-r->slow)*r->body;
    r->sib+=(hs-r->sib)*r->attack;
    r->broad+=(sum-r->broad)*r->attack;
    double rel=clip((r->sib/(r->broad+1e-7)-.11)*1.8,0,1);
    double target=r->control[ESS]*.0067*rel*clip(r->sib*2500,0,1);
    r->duck+=(target-r->duck)*(target>r->duck?r->attack:r->relax);
    double onset=clip((r->fast-1.42*r->slow)/(r->fast+1e-5),0,1);
    double gain=1+.006*r->control[PUNCH]*onset;
    for(int c=0;c<2;c++)pair[c]=(pair[c]-hiss[c]*r->duck)*gain;
}
float bs_deess(Engine *e){return atomic_load(&e->sibilance);}
float bs_compensation(Engine *e){return atomic_load(&e->compensation);}
