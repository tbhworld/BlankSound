struct Strip {
    _Atomic float target[11],peak;
    double gain[11],rate;
    Filter filter[10];
};
Strip *bs_strip(void){return calloc(1,sizeof(Strip));}
void bs_releaseStrip(Strip *s){free(s);}
void bs_stripSet(Strip *s,int i,float db){
    if(i>=0&&i<=10&&isfinite(db))atomic_store(&s->target[i],i==10?clip(db,-60,0):clip(db,-12,12));
}
float bs_stripPeak(Strip *s){return atomic_load(&s->peak);}
void bs_stripPrepare(Strip *s,double rate){
    s->rate=rate;
    for(int i=0;i<11;i++){
        s->gain[i]=atomic_load(&s->target[i]);
        if(i<10){s->filter[i]=(Filter){0};tune(s->filter+i,PEAK,freq[i],rate,s->gain[i],1.41);}
    }
    atomic_store(&s->peak,0);
}
void bs_add(Strip *s,const float *src,float *mix,int frames){
    if(!s||!src||!mix||!s->rate)return;
    double peak=0;
    for(int j=0;j<frames;j+=32){
        int n=frames-j<32?frames-j:32;
        for(int i=0;i<=10;i++){
            double next=ease(s->gain[i],atomic_load(&s->target[i]),n*(i==10?420:190)/s->rate);
            if(next!=s->gain[i]&&i<10)tune(s->filter+i,PEAK,freq[i],s->rate,next,1.41);
            s->gain[i]=next;
        }
        double gain=s->gain[10]<=-60?0:amp(s->gain[10]);
        for(int k=j*2;k<(j+n)*2;k++){
            double x=isfinite(src[k])?clip(src[k],-32,32):0;
            for(int i=0;i<10;i++)x=run(s->filter+i,x,k%2);
            x*=gain;peak=fmax(peak,fabs(x));mix[k]+=(float)x;
        }
    }
    atomic_store(&s->peak,fmax(peak,atomic_load(&s->peak)*exp(-frames/(.22*s->rate))));
}
