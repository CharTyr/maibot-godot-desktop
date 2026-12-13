"""Offline source for Mai Valley's original environmental loops. Python, NumPy, SciPy, FFmpeg."""
from pathlib import Path
import numpy as np
from scipy.signal import butter, sosfilt
import subprocess

OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'ambience'
OUT.mkdir(parents=True, exist_ok=True)
SR = 32000
rng = np.random.default_rng(425)
rand = rng.uniform
pi2 = np.pi * 2

def band(n, lo, hi):
    filt = butter(2, [lo,hi], btype='band', fs=SR, output='sos')
    noise = rng.normal(size=n)
    # Warm the filter with the loop's own tail.
    result = sosfilt(filt, np.r_[noise[-2048:],noise])[-n:]
    return result / (np.std(result)+1e-8)

def start(seconds):
    global mix,t
    mix = np.zeros((int(SR*seconds),2))
    t = np.arange(len(mix))/SR

def air(lo,hi,amp,rate):
    shared = band(len(t),lo,hi)
    for c in range(2):
        layer = shared * .72 + band(len(t),lo,hi)*.70
        env = band(len(t),.05,rate)
        mix[:,c] += amp * layer * (1+.28*np.tanh(env))

def place(s, x, pan, echo=0):
    pos = (round(s*SR)+np.arange(len(x))) % len(mix)
    mix[pos] += x[:,None]*np.sqrt([1-pan,1+pan])
    if echo:
        place(s+.084,x*echo,-pan*.5)
        place(s+.173,x*echo*.41,pan*.32)

def note(d,curve,attack=.08):
    u=np.arange(round(d*SR))/(d*SR)
    f=np.interp(u,np.linspace(0,1,len(curve)),curve)
    phase=pi2*np.cumsum(f*(1+.006*np.sin(u*d*pi2*35)))/SR
    env=np.minimum(1,u/attack)*np.minimum(1,(1-u)/.26)*np.sin(np.pi*u)**.38
    return env*(np.sin(phase)+.104*np.sin(2*phase)+.033*np.sin(3*phase))

def bake(name,rms):
    mix[:] *= min(rms / np.sqrt(np.mean(mix**2)),.76/np.max(np.abs(mix)))
    subprocess.run(['ffmpeg','-loglevel','error','-y','-f','f32le','-ac','2','-ar',str(SR),
                    '-i','-','-c:a','libvorbis','-q:a','4',str(OUT/(name+'.ogg'))],
                   input=mix.astype('<f4').tobytes(),check=True)

start(17)
air(65,235,.36,.32)
air(220,1050,.34,.74)
air(950,4600,.24,1.4)
air(3100,7800,.09,2.1)
mix[:] *= (1+.28*np.sin(pi2*t*2/17)+.13*np.sin(pi2*t*5/17))[:,None]
for i in range(44):
    n=int(rand(.07,.43)*SR)
    place(rand(0,17),band(n,1700,6300)*np.hanning(n)*rand(.04,.28),rand(-.82,.82))
bake('canopy',.132)

start(13)
air(118,510,.32,1.2)
air(540,3150,.35,3)
air(2250,8200,.14,2)
for i in range(2250):
    f=rand(380,1300)*(1.75 if i%4 else .66)
    u=np.arange(round(SR*rand(.011,.09)))/SR
    bubble=np.sin(pi2*f*u*(1+u*rand(1.5,5))) * np.exp(-u*rand(55,160))*np.minimum(u*1450,1)
    place(rand(0,13),bubble*rand(.12,1.15),rand(-.9,.9))
bake('brook',.145)

start(19)
air(105,690,.38,.6)
air(730,3850,.29,1.5)
air(3700,11000,.24,2.3)
for i in range(2700):
    n=int(rand(.013,.089)*SR)
    u=np.arange(n)/SR
    tap=band(n,rand(750,2600),rand(4500,10800))*np.minimum(u*4000,1)*np.exp(-u*rand(74,235))
    place(rand(0,19),tap*rand(.08,1.25),rand(-.96,.96))
for i in range(84):
    f=rand(460,1600)
    place(rand(0,19),note(.033,[f*.75,f*1.1,f])*rand(.2,1.1),rand(-.85,.85))
bake('rain',.143)

start(13)
air(70,410,.19,.68)
air(370,1450,.11,.89)
for i in range(410):
    u=np.arange(4000)/SR
    f=rand(171,530)
    tap=band(len(u),190,2650)*.65+np.sin(pi2*f*u)+.35*np.sin(pi2*1.52*f*u)
    place(rand(0,13),tap*np.exp(-u*rand(37,91))*np.minimum(u*750,1)*rand(.08,.7),rand(-.94,.94),.14)
bake('roof',.117)

start(29)
for j,s in enumerate([.67,3.8,7.6,9.9,15.6,18.2,23.7,26.0]):
    pitch=rand(1730,2670)
    pan=rand(-.82,.82)
    vol=rand(.28,.68)
    song=[(.16,[.8,1.15,1.22,1.17,.84]),(.09,[.84,1.28,1.33]),(.21,[1.09,1.08,.72,.9,.65])]
    if j%3==1: song=[(.064,[1.38,1.03,.9]),(.122,[.97,1.38,1.44,1.04])]*2
    if j%3==2: song=[(.26,[.86,.94,1.08,1.09,.81])]+[(.068,[1.22,1.35,1.05])]*4
    for d,f in song:
        place(s,note(d,np.array(f)*pitch)*rand(.55,1)*vol,pan,.19)
        s+=d+rand(.038,.104)
bake('songbirds',.058)

start(23)
for pan,base,period in [(-.7,3860,.94),(.54,3310,1.53),(.13,4650,2.35)]:
    for s in np.arange(rand(0,1),22,period):
        if rand()<.26: continue
        v=rand(.26,.76)
        for j in range(int(rand(3,6))):
            f=base*rand(.98,1.03)
            place(s+j*.060,note(.041,[f,f*1.04,f*.98],.27)*v,pan,.105)
air(2900,4900,.009,1.5)
bake('crickets',.057)
