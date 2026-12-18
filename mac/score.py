"""Build the original industrial room and rapid cue beds with NumPy + ffmpeg."""
import subprocess, pathlib
import numpy as np
root=pathlib.Path(__file__).parent
rate=32000
rng=np.random.default_rng(614)
pi=np.pi

def generate(name,seconds,fast):
    t=np.arange(seconds*rate)/rate
    def wave(f): return np.sin(2*pi*round(f*seconds)*t/seconds)
    def air(mid,width):
        freqs=np.fft.rfftfreq(len(t),1/rate)
        data=np.fft.rfft(rng.normal(size=len(t)))
        z=np.fft.irfft(data*np.exp(-.5*((freqs-mid)/width)**2))
        return z/z.std()
    # A distant fan, bowed-metal resonances and a narrow air band.
    breath=.67+.17*wave(.125)+.09*wave(.375)
    fan=.14*wave(48)+.09*wave(96.16)+.07*wave(95.84)+.035*wave(143.95)
    steel=.041*air(73,1.4)+.032*air(146,2.1)+.022*air(228,3.8)
    room=breath*(fan+steel)+.022*air(690,360)+.007*air(4500,1860)
    if not fast:
        for i,pitch in enumerate([98,92.5,73.4,87.3]):
            x=(t-12*i)%48
            env=np.sin(pi*np.minimum(x/18,1))**2
            room+=env*(.064*wave(pitch)+.041*wave(pitch*1.997)+.031*wave(pitch*3.007))
    # Mechanical impacts with a spring tail. All events wrap at the loop point.
    def strike(when,weight,high):
        n=int(rate*.83)
        u=np.arange(n)/rate
        snap=rng.normal(size=n)*np.exp(-220*u)
        clank=np.sin(2*pi*(887 if high else 519)*u)*np.exp(-43*u)
        kick=np.sin(2*pi*(77*u+1.12*(1-np.exp(-66*u))))*np.exp(-12*u)
        hit=(.065*snap+.095*clank+.27*kick)*weight
        for delay,gain in [(0,1),(.047,.23),(.141,.11),(.273,.053)]:
            room[(np.arange(n)+round(rate*(when+delay)))%len(t)]+=gain*hit
    for i in range(seconds*(2 if fast else 1)):
        strike(i*(.5 if fast else 1),1 if i%4==0 else .52,i%2)
        if i%4==3: strike(i*(.5 if fast else 1)+.22,.39,True)
    y=np.tanh(room*1.6)
    subprocess.run(['ffmpeg','-loglevel','error','-y','-f','f32le','-ar',str(rate),'-ac','1','-i','-','-c:a','aac','-b:a','80k',str(root/(name+'.m4a'))],input=y.astype('<f4').tobytes(),check=True)
generate('Room',48,False)
generate('Drill',8,True)
