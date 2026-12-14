import numpy as np, scipy.signal as sg, wave, sys
SR=44100
rng=np.random.default_rng(7)
def t(d): return np.arange(int(SR*d))/SR
def bp(x,lo,hi,o=2): return sg.sosfilt(sg.butter(o,[lo,hi],'band',fs=SR,output='sos'),x)
def lp(x,f,o=2): return sg.sosfilt(sg.butter(o,f,'low',fs=SR,output='sos'),x)
def hp(x,f,o=2): return sg.sosfilt(sg.butter(o,f,'high',fs=SR,output='sos'),x)
def sweep_noise(d,f0,f1,q=0.35,steps=40):
    n=rng.standard_normal(int(SR*d)); out=np.zeros_like(n); L=len(n); seg=L//steps
    for i in range(steps):
        f=f0*(f1/f0)**(i/(steps-1)); a,b=i*seg,min(L,(i+1)*seg+512)
        y=bp(n[max(0,a-512):b],f*(1-q),f*(1+q)); out[a:b]+=y[-(b-a):]*np.hanning(b-a)*1.0 if False else y[-(b-a):]
    return out
def ring(d,freqs,decays,amps,vib=0.0):
    tt=t(d); y=np.zeros_like(tt)
    for f,dc,a in zip(freqs,decays,amps):
        ph=2*np.pi*f*tt+vib*np.sin(2*np.pi*7*tt)*f/1000
        y+=a*np.sin(ph+rng.uniform(0,6))*np.exp(-tt/dc)
    return y
def verb(x,d=0.8,mix=0.25,dark=2500):
    ir=rng.standard_normal(int(SR*d))*np.exp(-t(d)/(d/5)); ir=lp(ir,dark); ir/=np.abs(ir).sum()**0.5*8
    w=sg.fftconvolve(x,ir)[:len(x)+int(SR*d)]
    y=np.concatenate([x,np.zeros(len(w)-len(x))])
    return y+mix*w/np.max(np.abs(w)+1e-9)*np.max(np.abs(x))
def save(name,y,peak=0.9):
    y=y/np.max(np.abs(y))*peak
    fade=int(SR*0.01); y[-fade:]*=np.linspace(1,0,fade)
    with wave.open(name,'w') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y*32767).astype(np.int16).tobytes())

# Throw: fast metallic "shhk" whoosh
d=0.38; tt=t(d)
wh=sweep_noise(d,7500,2200)*np.clip(tt/0.025,0,1)*np.exp(-np.maximum(tt-0.03,0)/0.08)
shing=ring(d,[2870,4730,6310,8120],[0.09,0.07,0.05,0.04],[0.5,0.4,0.3,0.2])*np.clip(tt/0.004,0,1)
fwip=np.sin(2*np.pi*(260-300*tt)*tt)*np.exp(-tt/0.05)*0.5
save(sys.argv[1]+'/kunai_throw.wav',verb(wh*1.2+shing*0.45+fwip,0.4,0.15,4000))

# Stick: thunk + twanging metallic ring
d=0.55; tt=t(d)
thunk=np.sin(2*np.pi*(140*np.exp(-tt/0.05)+60)*tt)*np.exp(-tt/0.06)
click=lp(rng.standard_normal(len(tt)),2200)*np.exp(-tt/0.012)
tw=ring(d,[1830,3090,5210,7380],[0.22,0.16,0.1,0.07],[0.6,0.45,0.3,0.18],vib=3.0)
save(sys.argv[1]+'/kunai_stick.wav',verb(thunk*0.9+click*0.8+tw*0.5,0.5,0.2,3000))

# Pull: rising magnetic drone with grinding chains
d=0.95; tt=t(d)
f=55+70*(tt/d)**1.5; ph=2*np.cumsum(np.pi*f)/SR
saw=sg.sawtooth(ph)+0.6*sg.sawtooth(ph*2.01)
raw=saw*(0.6+0.4*np.sin(2*np.pi*(8+30*tt/d)*tt)); lo=lp(raw,600); hi=lp(raw,2400); k=tt/d
drone=lo*(1-k)+hi*k
whine=np.sin(2*np.cumsum(np.pi*(350+1100*(tt/d)**2))/SR)*0.25
grind=bp(rng.standard_normal(len(tt)),1500,5000)*(0.5+0.5*np.sign(np.sin(2*np.pi*(14+26*tt/d)*tt)))*0.35
env=np.clip(tt/0.12,0,1)*(0.5+0.5*tt/d)
save(sys.argv[1]+'/kunai_pull.wav',(drone+whine+grind)*env)

# Crash: heavy metal clang over a sub boom, dark tail
d=1.3; tt=t(d)
clang=ring(d,[310,527,866,1334,2108,3390,4780],[0.5,0.42,0.33,0.25,0.18,0.12,0.08],[0.7,0.6,0.55,0.45,0.35,0.25,0.15],vib=1.5)
boom=np.sin(2*np.pi*(45+90*np.exp(-tt/0.08))*tt)*np.exp(-tt/0.35)*1.4
burst=lp(rng.standard_normal(len(tt)),3500)*np.exp(-tt/0.04)*0.9
crunch=bp(rng.standard_normal(len(tt)),300,1200)*np.exp(-tt/0.15)*0.5
save(sys.argv[1]+'/kunai_crash.wav',verb(clang*0.6+boom+burst+crunch,1.2,0.35,1800),0.95)
print('ok')
