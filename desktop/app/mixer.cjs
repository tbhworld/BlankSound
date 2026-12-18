const num=(n,a,b)=>Number.isInteger(n)&&n>=a&&n<=b;
const vector=(v,n,lo,hi)=>Array.isArray(v)&&v.length===n&&v.every(x=>num(x,lo,hi));
function commands({mix:m,model,ears,original,sync=false,direct=true},sony=[]){
  const {pro:p,controls:c,eq,signature:f}=m;
  if(!vector(eq,10,-12,12)||!vector(c,8,0,150)||!vector(f,13,-100,100)||!vector(ears,6,-6,6)||
     !num(model,0,19)||!num(p.sub,0,100)||!num(p.hz,4500,10000)||!num(p.punch,-100,100)||!num(p.ess,0,100)||
     !Array.isArray(p.filters)||p.filters.length>20) throw Error('invalid');
  // Models 7–14 have dedicated Apple filters. Unknown measurements use flat correction.
  if(model>6){sync=false;sony=[];}
  const results=['model '+(model<=14?model:0),'direct '+(direct?1:0)];
  eq.forEach((value,i)=>results.push('eq '+i+' '+value));
  [...c,original?1:0,-1,p.sub,p.punch,p.ess,p.hz,sync===true?1:0,...f,...ears].forEach((value,i)=>results.push('set '+i+' '+value));
  for(let i=0;i<20;i++){
    const b=p.filters[i];
    if(!b||!b.enabled)results.push('band '+i+' 0 0 0 0 1');
    else{
      if(!num(b.hz,20,20000)||!num(b.gain,-120,120)||!num(b.q,20,1000)||!num(b.kind,0,2)||!num(b.scope,0,2))throw Error('invalid');
      results.push(['band',i,b.kind,b.scope,b.hz,b.gain/10,b.q/100].join(' '));
    }
  }
  for(let i=0;i<10;i++)results.push(['sony',i,sony.length,sony[i]||0].join(' '));
  return results.join('\n');
}
module.exports={commands,num};
