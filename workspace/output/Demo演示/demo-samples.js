// 原创中文合成口播与固定节拍素材；只构造源轨。所有任务输出仍经过 AudioLab.run。
const DemoSamples = (() => {
  const labels = {
    groove:'低音、拨弦与鼓组', speech:'干净中文口播', stereo:'左右交替的拨弦',
    interview:'中文口播＋拨弦伴奏（人声居中）', noisy:'风扇底噪中的口播', drums:'独立节奏组',
    official:'官方原始 PCM', reference:'4 秒定量对照'
  };
  const tasks = {
    eq:['groove','drums','先听低音和拨弦的亮度，再切换「低频温暖」与「人声清晰」。'],
    separate:['interview','drums','先听口播与琴声，再分别播放估计人声和残余伴奏。琴声左右分布，口播居中。'],
    mix:['speech','stereo','A 是独立口播，B 是独立拨弦。试着把 B 的增益从 0 拉到 0.6。'],
    cascade:['stereo','drums','A 是左右拨弦，经过声场；B 是直接混入的节奏组。可切换 EQ 比较。'],
    remix:['interview','drums','先试听分出的两路，再把残余伴奏的增益拉低，听口播如何突出。'],
    denoise:['noisy','drums','先听开头 0.6 秒风扇底噪，再比较口播停顿处的噪声。'],
    field:['stereo','drums','戴耳机听每个音的左右位置。将宽度设为 0，再设为 1 比较。']
  };
  const cache = new Map();
  function synthesize(id) {
    const raw=atob(SAMPLE_VOICE_PCM);
    const bytes=Uint8Array.from(raw,c=>c.charCodeAt(0));
    const pcm=new DataView(bytes.buffer);
    const n=bytes.length/2,rate=AudioLab.RATE;
    let peak=1;
    for(let i=0;i<n;i++)peak=Math.max(peak,Math.abs(pcm.getInt16(i*2,true)));
    const out=AudioLab.makeBuffer(Math.ceil((n/24000+1.2)*rate));
    const left=out.getChannelData(0),right=out.getChannelData(1);
    const notes=[60,64,67,72,57,64,69,72,53,60,65,69,55,62,67,71];
    let seed=1907,smooth=0;
    for(let i=0;i<left.length;i++) {
      const t=i/rate, pos=(t-0.6)*24000, j=Math.floor(pos);
      let voice=0;
      if(j>=0 && j<n-1) voice=0.64*((1-pos+j)*pcm.getInt16(2*j,true)+(pos-j)*pcm.getInt16(2*(j+1),true))/peak;
      const step=Math.floor(t/0.25),age=t-step*0.25;
      const hz=440*2**((notes[step%notes.length]-69)/12);
      const phase=2*Math.PI*hz*age;
      const pluck=.33*Math.min(1,age/.007)*Math.exp(-11*age)*(Math.sin(phase)+.28*Math.sin(2*phase)+.15*Math.sin(3*phase));
      const beat=t%0.5;
      seed=(Math.imul(seed,1664525)+1013904223)>>>0;
      const white=2*seed/4294967296-1;
      smooth=.92*smooth+.08*white;
      const noise=.055*white+.15*smooth+.03*Math.sin(2*Math.PI*100*t);
      const rhythm=.31*Math.sin(2*Math.PI*(54*beat+1.8*(1-Math.exp(-38*beat))))*Math.exp(-12*beat)+.08*white*Math.exp(-75*age);
      const fade=Math.min(1,t/.01,(out.length-i)/(rate*.05));
      const pl=pluck*(step%2?.04:1),pr=pluck*(step%2?1:.04);
      const pair=id==='speech'?[voice,voice]:id==='noisy'?[voice+noise,voice+noise]:
        id==='interview'?[voice+pl,voice+pr]:id==='stereo'?[pl,pr]:
        id==='drums'?[rhythm,rhythm]:[pl+rhythm,pr+rhythm];
      left[i]=pair[0]*fade;right[i]=pair[1]*fade;
    }
    return out;
  }
  function get(id) {
    if(!cache.has(id)) cache.set(id,synthesize(id));
    return cache.get(id);
  }
  return {labels,tasks,get};
})();
