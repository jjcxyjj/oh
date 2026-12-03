// 已知真值的 4 秒测试信号。以下函数只造输入和参考轨，输出始终由 AudioLab.run 计算。
const ReferenceAudio = (() => {
  function create() {
    const rate=AudioLab.RATE, frames=4*rate;
    const make=()=>AudioLab.makeBuffer(frames);
    const a=make(), b=make(), clean=make(), center=make();
    let seed=20261202;
    function noise() {
      seed=(Math.imul(seed,1664525)+1013904223)>>>0;
      return 0.06*(2*seed/4294967296-1);
    }
    for(let i=0;i<frames;i++) {
      const t=i/rate, beat=Math.max(0,t-0.5)%0.5;
      const env=t<0.5?0:Math.min(1,beat*50)*Math.exp(-5*beat);
      const note=[220,261.626,329.628,293.665][Math.floor(Math.max(0,t-0.5)*2)%4];
      const mid=env*(0.34*Math.sin(2*Math.PI*note*t)+0.12*Math.sin(4*Math.PI*note*t));
      const side=env*0.23*Math.sin(2*Math.PI*1230*t);
      const bass=0.22*Math.sin(2*Math.PI*90*t)*Math.exp(-9*(t%0.5));
      for(let ch=0;ch<2;ch++) {
        const signal=mid+(ch===0?side:-side);
        center.getChannelData(ch)[i]=mid;clean.getChannelData(ch)[i]=signal;
        a.getChannelData(ch)[i]=signal+noise(); b.getChannelData(ch)[i]=bass;
      }
    }
    return {a,b,clean,center};
  }
  function snr(reference, actual) {
    let signal=0,error=0;
    for(let ch=0;ch<2;ch++) {
      const x=reference.getChannelData(ch),y=actual.getChannelData(ch);
      for(let i=0;i<x.length;i++) {signal+=x[i]*x[i];error+=(x[i]-y[i])**2;}
    }
    return 10*Math.log10(signal/Math.max(error,1e-30));
  }
  return {create,snr};
})();
