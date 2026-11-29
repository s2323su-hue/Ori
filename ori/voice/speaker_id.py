"""Recognise your voice, so a video or someone on TV can't give Ori commands.

A small speaker-embedding model (CAM++, trained on VoxCeleb, run with
sherpa-onnx) turns a few seconds of speech into a "voiceprint". You teach Ori
once ("Hey Jarvis, learn my voice": five sentences); after that every request
is compared with your voiceprint and ignored if it doesn't match.

Needs:  pip install sherpa-onnx   (bash ~/ori-next/ori/tools/setup_voice_id.sh)
The model (~30 MB) is downloaded the first time.
"""
import logging
import shutil
import urllib.request

import numpy as np

from ..core.config import DATA_DIR, MODELS_DIR

log = logging.getLogger("voice-id")
RATE = 16000
MODEL = MODELS_DIR / "speaker" / "campplus_en_voxceleb_16k.onnx"
URLS = [
    "https://huggingface.co/csukuangfj/speaker-embedding-models/resolve/main/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx",
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/wespeaker_en_voxceleb_CAM++.onnx",
]
PRINT = DATA_DIR / "my_voice.npy"


class VoiceID:
    def __init__(self, cfg):
        self.cfg = cfg
        self.extractor = None
        self.ref = None
        if not cfg.get("voice_id", True):
            return
        try:
            import sherpa_onnx
        except ImportError:
            log.info("voice recognition off: sherpa-onnx isn't installed "
                     "(bash ~/ori-next/ori/tools/setup_voice_id.sh)")
            return
        if not self._ensure_model():
            return
        try:
            conf = sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=str(MODEL), num_threads=2)
            self.extractor = sherpa_onnx.SpeakerEmbeddingExtractor(conf)
        except Exception as exc:
            log.warning("voice recognition model failed to load: %s", exc)
            return
        if PRINT.exists():
            try:
                self.ref = np.load(PRINT)
                log.info("voice recognition on: only your voice can give commands")
            except Exception as exc:
                log.warning("couldn't read your voiceprint (%s); say 'learn my voice' again", exc)
        else:
            log.info("voice recognition ready: say 'Hey Jarvis, learn my voice' to set it up")

    @property
    def available(self):
        return self.extractor is not None

    @property
    def enrolled(self):
        return self.extractor is not None and self.ref is not None

    def _ensure_model(self):
        if MODEL.exists():
            return True
        MODEL.parent.mkdir(parents=True, exist_ok=True)
        for url in URLS:
            try:
                log.info("downloading the voice recognition model (~30 MB, first time only)…")
                tmp = MODEL.with_suffix(".part")
                with urllib.request.urlopen(url, timeout=60) as r, open(tmp, "wb") as f:
                    shutil.copyfileobj(r, f)
                tmp.rename(MODEL)
                return True
            except Exception as exc:
                log.warning("download from %s failed: %s", url.split("/")[2], exc)
        return False

    def embed(self, pcm):
        """16 kHz 16-bit mono PCM -> unit-length voiceprint (or None if too short)."""
        audio = np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0
        if len(audio) < RATE * 0.6:
            return None
        stream = self.extractor.create_stream()
        stream.accept_waveform(sample_rate=RATE, waveform=audio)
        stream.input_finished()
        if not self.extractor.is_ready(stream):
            return None
        v = np.array(self.extractor.compute(stream), dtype=np.float32)
        n = np.linalg.norm(v)
        return v / n if n else None

    def score(self, pcm):
        """Similarity to your voice: around 0.6-0.8 for you, below 0.3 for others. None = can't tell."""
        if not self.enrolled:
            return None
        v = self.embed(pcm)
        return None if v is None else float(np.dot(v, self.ref))

    def is_you(self, pcm):
        """True / False, or None when there's no voiceprint or too little speech to tell."""
        s = self.score(pcm)
        if s is None:
            return None
        seconds = len(pcm) / 2 / RATE
        # Short requests ("pause") carry less voice; be a little more forgiving there.
        need = float(self.cfg.get("voice_match", 0.40)) - (0.08 if seconds < 1.5 else 0.0)
        log.info("voice match %.2f (needs %.2f)", s, need)
        return s >= need

    def save(self, clips):
        vecs = [v for v in (self.embed(c) for c in clips) if v is not None]
        if len(vecs) < 3:
            return False
        ref = np.mean(vecs, axis=0)
        ref /= np.linalg.norm(ref)
        PRINT.parent.mkdir(parents=True, exist_ok=True)
        np.save(PRINT, ref)
        self.ref = ref
        spread = min(float(np.dot(v, ref)) for v in vecs)
        log.info("voiceprint saved from %d clips (lowest match %.2f)", len(vecs), spread)
        return True

    def forget(self):
        self.ref = None
        try:
            PRINT.unlink()
        except OSError:
            pass
