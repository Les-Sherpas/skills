#!/usr/bin/env python3
"""Audio -> horodatage au mot (faster-whisper, français).

Usage : .venv/bin/python transcribe.py [--script script.json] <fichier.wav> [...]
Écrit <fichier>.json à côté : {"duration", "text", "words": [{"w", "start", "end"}]}
et affiche le texte entendu, à comparer au script.

Whisper écrit parfois de travers un mot bien prononcé (« Pêment » pour « paiement »). Les sous-titres
reprennent cette transcription : corrige l'orthographe, sans toucher à la voix ni aux horodatages,
avec `fixes` dans le bloc du script ({"mot entendu": "mot écrit"}, comparés sans espaces autour).
Le bloc est celui dont l'id est le nom du fichier (voice/01-depassement.wav -> "01-depassement").
"""
import json, pathlib, sys, wave

from faster_whisper import WhisperModel

CONFIG = json.loads((pathlib.Path(__file__).resolve().parent.parent / "config.json").read_text())


def main():
    args = sys.argv[1:]
    fixes = {}
    if args[:1] == ["--script"]:
        if len(args) < 2:
            sys.exit(__doc__)
        fixes = {b["id"]: b.get("fixes", {}) for b in json.loads(pathlib.Path(args[1]).read_text())}
        args = args[2:]
    if not args:
        sys.exit(__doc__)
    model = WhisperModel(CONFIG["whisper_model"], device="cpu", compute_type="int8")
    for path in map(pathlib.Path, args):
        segments, _ = model.transcribe(str(path), language="fr", word_timestamps=True, vad_filter=False)
        block_fixes = fixes.get(path.stem, {})
        # Le mot garde son espace de tête : "".join recolle « Écrivez-moi » sans espace parasite.
        words, used = [], set()
        for s in segments:
            for w in s.words:
                lead, token = w.word[: len(w.word) - len(w.word.lstrip())], w.word.strip()
                if token in block_fixes:
                    used.add(token)
                words.append({"w": lead + block_fixes.get(token, token),
                              "start": round(w.start, 3), "end": round(w.end, 3)})
        with wave.open(str(path)) as f:
            duration = f.getnframes() / f.getframerate()
        text = "".join(w["w"] for w in words).strip()
        path.with_suffix(".json").write_text(json.dumps(
            {"duration": round(duration, 3), "text": text, "words": words}, ensure_ascii=False, indent=1))
        print(f"{path.stem}\t{duration:.2f} s\t{text}")
        for unused in sorted(set(block_fixes) - used):
            # Voix régénérée ou entendue autrement : la correction ne s'applique plus, le sous-titre peut être faux.
            print(f"  ATTENTION : correction « {unused} » sans effet sur {path.stem}, relis le sous-titre")


if __name__ == "__main__":
    main()
