#!/usr/bin/env python3
"""Hauteur de la voix, de tts.py à assemble.sh : aucun bloc ne doit devenir aigu (effet « hélium »).

Blocs de test : un la à 440 Hz au format que rend VoiceStudio (24 kHz, mono, 16 bits). On mesure la hauteur par
comptage des passages à zéro, après chaque étape :
  1. tts.speed_up (l'accélération `voicestudio.speed`) : même fréquence d'échantillonnage, même hauteur ;
  2. assemble.sh sur plusieurs blocs enchaînés : chaque bloc garde sa hauteur dans le MP4.
Contrôle de timbre : controle-voix.sh signale un bloc trop brillant (la prise « hélium » du 25/11 était à -11 dB de
part d'énergie entre 4 et 8 kHz, les blocs normaux entre -21 et -15 dB) et laisse passer les blocs normaux.
Lancer : python3 scripts/tests/voix-hauteur.test.py  (ffmpeg, ffprobe, jq et node requis, comme assemble.sh)
"""
import array, importlib.util, json, pathlib, shutil, subprocess, sys, tempfile, unittest

sys.dont_write_bytecode = True  # importer tts.py ne doit pas laisser de __pycache__ dans le skill

HERE = pathlib.Path(__file__).resolve().parent
SCRIPTS = HERE.parent
HZ = 440.0
RATE, CODEC, CHANNELS = 24000, "pcm_s16le", 1  # ce que rend VoiceStudio


def run(*cmd):
    subprocess.run(cmd, check=True, capture_output=True)


def tone(path, seconds=3):
    run("ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", f"sine=frequency={HZ}:sample_rate={RATE}:duration={seconds}",
        "-ac", str(CHANNELS), "-c:a", CODEC, str(path))


def probe(path, field):
    return subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", f"stream={field}",
                           "-of", "csv=p=0", str(path)], check=True, capture_output=True, text=True).stdout.strip()


def pitch(path, start=0.0, length=None):
    """Hauteur en Hz du fichier, mesurée sur une seconde de 48 kHz mono (passages à zéro montants)."""
    cmd = ["ffmpeg", "-v", "error", "-ss", str(start)] + (["-t", str(length)] if length else []) + \
          ["-i", str(path), "-vn", "-f", "f32le", "-ac", "1", "-ar", "48000", "-"]
    raw = subprocess.run(cmd, check=True, capture_output=True).stdout
    samples = array.array("f")
    samples.frombytes(raw)
    crossings = sum(1 for a, b in zip(samples, samples[1:]) if a < 0 <= b)
    return crossings / (len(samples) / 48000)


def load_tts():
    spec = importlib.util.spec_from_file_location("tts", SCRIPTS / "tts.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class VoiceKeepsItsPitch(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)

    def test_speed_up_keeps_pitch_and_sample_rate(self):
        tts = load_tts()
        speed = float(tts.CONFIG["voicestudio"]["speed"])
        self.assertNotEqual(speed, 1.0, "le test ne prouve rien sans accélération")
        wav = self.tmp / "00-intro.wav"
        tone(wav)
        tts.speed_up(wav, speed)
        self.assertEqual(probe(wav, "sample_rate"), str(RATE))
        self.assertAlmostEqual(pitch(wav), HZ, delta=HZ * 0.01)
        self.assertAlmostEqual(float(probe(wav, "duration")), 3 / speed, delta=0.05)

    def test_assembled_video_keeps_every_block_pitch(self):
        work = self.tmp / "work"
        (work / "seq").mkdir(parents=True)
        (work / "voice").mkdir()
        blocks = [{"id": bid, "titre": bid, "text": ""} for bid in ("00-intro", "01-suite")]
        for block in blocks:
            tone(work / "voice" / f"{block['id']}.wav")
            run("ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=64x64:r=30:d=5",
                "-c:v", "libx264", "-pix_fmt", "yuv420p", str(work / "seq" / f"{block['id']}.mp4"))
        (work / "script.json").write_text(json.dumps(blocks))
        out = self.tmp / "out.mp4"
        run("bash", str(SCRIPTS / "assemble.sh"), str(work), str(out))
        self.assertEqual(probe(out, "sample_rate"), "48000")
        for i, block in enumerate(blocks):
            with self.subTest(block=block["id"]):
                # La voix démarre à 0,3 s dans une séquence de 5 s : on mesure ses 2 s centrales.
                self.assertAlmostEqual(pitch(out, start=i * 5 + 1.0, length=2.0), HZ, delta=HZ * 0.01)


class BrightTakeIsFlagged(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir, ignore_errors=True)

    def voice(self, name, high):
        """Grave à 200 Hz plus un souffle à 6 kHz d'amplitude `high` (0,02 : voix normale ; 0,2 : prise brillante)."""
        run("ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i",
            f"aevalsrc=0.3*sin(2*PI*200*t)+{high}*sin(2*PI*6000*t):s=24000:d=3", str(self.dir / f"{name}.wav"))

    def check(self):
        return subprocess.run(["bash", str(SCRIPTS / "controle-voix.sh"), str(self.dir)], capture_output=True, text=True)

    def test_normal_blocks_pass(self):
        self.voice("00-intro", 0.02)
        self.voice("01-suite", 0.03)
        res = self.check()
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_bright_block_fails_and_is_named(self):
        self.voice("00-intro", 0.02)
        self.voice("01-brillant", 0.2)
        res = self.check()
        self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
        self.assertRegex(res.stdout, r"01-brillant\t.*TROP BRILLANT")
        self.assertRegex(res.stdout, r"00-intro\t.*ok")

    def test_unreadable_block_is_named_and_does_not_abort_silently(self):
        (self.dir / "00-coupe.wav").write_bytes(b"RIFF")  # bloc laissé par un tts.py coupé en pleine génération
        self.voice("01-intro", 0.02)
        res = self.check()
        self.assertEqual(res.returncode, 2, res.stdout + res.stderr)
        self.assertIn("Mesure impossible sur le bloc 00-coupe", res.stderr)
        self.assertRegex(res.stdout, r"01-intro\t.*ok")

    def test_leftover_fast_wav_is_not_a_block(self):
        self.voice("00-intro", 0.02)
        shutil.copyfile(self.dir / "00-intro.wav", self.dir / "00-intro.fast.wav")
        res = self.check()
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertNotIn("fast", res.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
