"""Small mono effects chain for the interrogator. Never applied to player input."""
import io
import wave
import numpy as np


def interrogator(wav, final=False):
    with wave.open(io.BytesIO(wav), 'rb') as src:
        rate = src.getframerate()
        x = np.frombuffer(src.readframes(src.getnframes()), '<i2') / 32768.
    # Slightly slower and lower, with short, subdued concrete-room reflections.
    rate = round(rate * .91)
    x = np.tanh(1.55 * x)
    y = np.pad(x, (0, int(.19 * rate)))
    for delay, gain in ((.021,.096), (.039,.067), (.074,.046), (.126,.027)):
        offset = round(rate * delay)
        y[offset:offset+len(x)] += gain * x
    y *= .84 / max(.7, np.max(np.abs(y)))
    if final:
        t = np.arange(round(rate * 1.65)) / rate
        phase = 2*np.pi*(56*t+6*(1-np.exp(-19*t)))
        hit = (.29*np.sin(phase)+.16*np.sin(2*phase)+.08*np.sin(3*phase))
        hit *= np.exp(-3.2*t)*(1-np.exp(-240*t))
        for onset in (0., .39):
            u = np.maximum(0,t-onset)
            hit += .10*np.sin(2*np.pi*435*u)*np.exp(-22*u)
        y = np.concatenate((hit, y))
    out = io.BytesIO()
    with wave.open(out,'wb') as dst:
        dst.setparams((1,2,rate,0,'NONE',''))
        dst.writeframes((np.clip(y,-1,1)*32767).astype('<i2').tobytes())
    return out.getvalue()
