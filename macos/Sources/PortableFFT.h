// Fixed 512-point transform used by the non-Accelerate builds.
// Same unscaled transform convention as the complex vDSP routine.
typedef int FFTDirection;
enum { FFT_FORWARD=1, FFT_INVERSE=-1 };
typedef struct {float re[256],im[256];} *FFTSetup;
static FFTSetup createFFT(void){
    FFTSetup p=malloc(sizeof *p);
    if(p)for(int j=0;j<256;j++){
        p->re[j]=cos(M_PI*j/256.); p->im[j]=sin(M_PI*j/256.);
    }
    return p;
}
static void portableFFT(FFTSetup p,float *re,float *im,int direction){
    for(unsigned i=1,j=0;i<512;i++){
        unsigned bit=256;
        while(j&bit){j^=bit;bit>>=1;}
        j|=bit;
        if(i<j){
            float a=re[i],b=im[i];re[i]=re[j];im[i]=im[j];re[j]=a;im[j]=b;
        }
    }
    for(int stride=1;stride<512;stride*=2){
        for(int start=0;start<512;start+=2*stride){
            for(int j=0;j<stride;j++){
                int a=start+j,b=a+stride,k=j*256/stride;
                float c=p->re[k],s=-direction*p->im[k];
                float x=re[b]*c-im[b]*s,y=re[b]*s+im[b]*c;
                re[b]=re[a]-x;im[b]=im[a]-y;re[a]+=x;im[a]+=y;
            }
        }
    }
}
