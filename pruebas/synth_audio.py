# Graba con Piper (voz es_ES-davefx-medium, CC0) cada pieza de pruebas/audio_keys.json en docs/audio/<nombre>.mp3
# Uso: python synth_audio.py <modelo.onnx> ; requiere piper-tts y ffmpeg. El nombre es el FNV-1a de core.js (clipName).
import json, os, re, subprocess, sys, wave
from piper import PiperVoice
from piper.config import SynthesisConfig
here = os.path.dirname(os.path.abspath(__file__)); out = os.path.join(here, '..', 'docs', 'audio'); os.makedirs(out, exist_ok=True)
def clip_name(k):
    h = 0x811c9dc5
    for ch in k: h ^= ord(ch); h = (h * 0x01000193) & 0xffffffff
    return f'{h:08x}'
def tts_text(k):
    t = re.sub(r'gc-(\d+)', r'ge ce \1', k)
    t = t.replace('→', ' hasta ').replace('·', ',').replace('/', ', ').replace('(', ', ').replace(')', '')
    return re.sub(r'\s+', ' ', t).strip(' ,') + '.'
voice = PiperVoice.load(sys.argv[1]); cfg = SynthesisConfig(length_scale=1.0)
keys = json.load(open(os.path.join(here, 'audio_keys.json'))); done = 0
for k in keys:
    f = os.path.join(out, clip_name(k) + '.mp3')
    if os.path.exists(f): continue
    tmp = '/tmp/_clip.wav'
    with wave.open(tmp, 'wb') as w: voice.synthesize_wav(tts_text(k), w, syn_config=cfg)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', tmp, '-af', 'silenceremove=start_periods=1:start_threshold=-50dB,areverse,silenceremove=start_periods=1:start_threshold=-50dB,areverse,apad=pad_dur=0.12',
                    '-ac', '1', '-ar', '22050', '-b:a', '40k', f], check=True)
    done += 1
json.dump({'voice': 'Piper es_ES-davefx-medium (dataset CC0)', 'clips': sorted(clip_name(k) for k in keys)}, open(os.path.join(out, 'index.json'), 'w'))
print('nuevos', done, 'total', len(keys))
