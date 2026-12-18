'use strict';
// Only rasterize on an interaction or model change. A small depth buffer keeps
// rotation available on machines where Electron has disabled GPU acceleration.
(() => {
  const canvas = document.querySelector('#product');
  const swatches = document.querySelector('#finishes');
  const ctx = canvas.getContext('2d');
  const size = canvas.width;
  const pixels = ctx.createImageData(size, size);
  const depth = new Float32Array(size*size);
  let frame = 0, yaw, pitch, drag, device, language, mesh, finish;

  function decode(part) {
    const bytes = s => Uint8Array.from(atob(s), c => c.charCodeAt(0)).buffer;
    const vertices = new Float32Array(bytes(part.vertices));
    const indices = new Uint16Array(bytes(part.indices));
    return {material:part.material, vertices, indices, projected:new Float32Array(vertices.length)};
  }

  // Barycentric interpolation of vertex lighting and depth in orthographic view.
  function triangle(v, a, b, c) {
    const x = v[a], y = v[a+1];
    const ax = v[b]-x, ay = v[b+1]-y, bx = v[c]-x, by = v[c+1]-y;
    const area = ax*by-ay*bx;
    if (area >= -0.00001) return;
    const left = Math.max(0, Math.ceil(Math.min(x,v[b],v[c])));
    const right = Math.min(size-1, Math.max(x,v[b],v[c]));
    const top = Math.max(0, Math.ceil(Math.min(y,v[b+1],v[c+1])));
    const bottom = Math.min(size-1, Math.max(y,v[b+1],v[c+1]));
    for (let j=top; j<=bottom; j++) {
      for (let i=left; i<=right; i++) {
        const u=((i-x)*by-(j-y)*bx)/area;
        const w=((j-y)*ax-(i-x)*ay)/area;
        const t=1-u-w;
        if (u<0 || w<0 || t<0) continue;
        const k=j*size+i, z=t*v[a+2]+u*v[b+2]+w*v[c+2];
        if (z<=depth[k]) continue;
        depth[k]=z;
        for (let channel=3; channel<6; channel++)
          pixels.data[k*4+channel-3]=t*v[a+channel]+u*v[b+channel]+w*v[c+channel];
        pixels.data[k*4+3]=255;
      }
    }
  }

  function paint() {
    frame=0;
    if (!mesh) return;
    depth.fill(-Infinity);
    pixels.data.fill(0);
    const sx=Math.sin(pitch), cx=Math.cos(pitch), sy=Math.sin(yaw), cy=Math.cos(yaw);
    const roll=device.startsWith('AirPods')&&!device.includes('Max')?-.05:.115;
    const sz=Math.sin(roll), cz=Math.cos(roll), zoom=size/5.28;
    for (const {vertices:v, indices, projected:p, material} of mesh.parts) {
      const color=finish.colors[material];
      const shiny=material==='metal'||material==='trim';
      for (let i=0; i<v.length; i+=3) {
        const y=cx*v[i+1]-sx*v[i+2], z=sx*v[i+1]+cx*v[i+2];
        const rx=cy*v[i]+sy*z;
        const X=cz*rx-sz*y, Y=sz*rx+cz*y, Z=cy*z-sy*v[i];
        if (i%6===0) {
          p[i]=size/2+X*zoom;
          p[i+1]=size/2+(.07-Y)*zoom;
          p[i+2]=Z;
        } else {
          const key=Math.max(0,-.41*X+.82*Y+.41*Z);
          const fill=Math.max(0,.92*X+.24*Y+.28*Z);
          const rim=Math.max(0,-.42*X+.35*Y-.83*Z);
          const intensity=.57+.46*key+.24*fill+.57*rim;
          const gloss=Math.pow(Math.max(0,-.31*X+.53*Y+.787*Z),shiny?36:14);
          const specular=(shiny?102:material==='pad'?23:17)*gloss;
          p[i]=(color>>16)*intensity+specular;
          p[i+1]=((color>>8)&255)*intensity+specular;
          p[i+2]=(color&255)*(intensity+.04*fill)+specular;
        }
      }
      for (let j=0; j<indices.length; j+=3)
        triangle(p, 6*indices[j], 6*indices[j+1], 6*indices[j+2]);
    }
    ctx.putImageData(pixels,0,0);
  }
  function invalidate() {
    if (!frame) frame=requestAnimationFrame(paint);
  }
  function reset() { const buds=device.startsWith('AirPods')&&!device.includes('Max'); yaw=buds?-.23:-.795; pitch=buds ? .12 : .18; invalidate(); }
  function rotate(x,y) { yaw=x; pitch=Math.max(-.88, Math.min(.88,y)); invalidate(); }
  canvas.onpointerdown=e=>{
    if (e.button!==0) return;
    canvas.setPointerCapture(e.pointerId);
    drag={id:e.pointerId,x:e.clientX,y:e.clientY,yaw,pitch};
  };
  canvas.onpointermove=e=>{
    if (drag?.id===e.pointerId) rotate(drag.yaw+(e.clientX-drag.x)/77,drag.pitch-(e.clientY-drag.y)/100);
  };
  canvas.onlostpointercapture=()=>{drag=null;};
  canvas.ondblclick=reset;
  canvas.onkeydown=e=>{
    if (e.key==='Home') reset();
    else if (e.key==='ArrowLeft'||e.key==='ArrowRight') rotate(yaw+(e.key==='ArrowLeft'?-.21:.21),pitch);
    else if (e.key==='ArrowDown'||e.key==='ArrowUp') rotate(yaw,pitch+(e.key==='ArrowDown'?-.15:.15));
    else return;
    e.preventDefault();
  };

  function updateFinish(value) {
    finish=value;
    for (const b of swatches.children) b.setAttribute('aria-pressed', b.dataset.finish===value.id);
    canvas.setAttribute('aria-label',device+' · '+finish[language]+'. '+canvas.title);
    invalidate();
  }
  function controls() {
    const ru=language==='ru';
    const key='product.finish.'+device;
    canvas.title=ru?'Вращайте мышью или стрелками. Двойной щелчок вернёт исходный ракурс.':'Drag or use arrow keys to rotate. Double-click to reset.';
    swatches.setAttribute('aria-label',ru?'Цвет наушников':'Headphone color');
    swatches.hidden=mesh.finishes.length===1;
    swatches.replaceChildren(...mesh.finishes.map(value=>{
      const button=document.createElement('button');
      button.type='button';
      button.dataset.finish=value.id;
      button.title=value[language];
      button.setAttribute('aria-label',button.title);
      button.style.setProperty('--swatch','#'+value.colors.body.toString(16).padStart(6,'0'));
      button.onclick=()=>{ localStorage.setItem(key,value.id); updateFinish(value); };
      return button;
    }));
    updateFinish(mesh.finishes.find(c=>c.id===localStorage.getItem(key)) || mesh.finishes[0]);
  }
  window.headphonePreview={
    async select(name, lang) {
      if (device===name && language===lang) return;
      language=lang;
      if (device===name) { if (mesh) controls(); return; }
      device=name;
      drag=mesh=null;
      swatches.replaceChildren();
      ctx.clearRect(0,0,size,size);
      try {
        const {data}=await window.blank.call('product',name);
        if (name!==device) return;
        mesh={finishes:data.finishes,parts:data.parts.map(decode)};
        reset();
        controls();
      } catch {
        if (device===name) canvas.title=lang==='ru'?'Превью недоступно':'Preview unavailable';
      }
    }
  };
})();
