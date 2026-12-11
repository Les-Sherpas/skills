#!/usr/bin/env python3
"""Script de voix off -> un WAV par bloc, voix du présentateur via l'API VoiceStudio.

Usage : tts.py <script.json> <dossier_voix> [--only id1,id2]
script.json : [{"id": "01-intro", "titre": "Intro", "text": "Salut tout le monde ! ...", "seed": 7}, ...]
  `titre` : nom du chapitre repris par assemble.sh, et titre affiché à l'écran quand la séquence en affiche un (la clôture n'en affiche pas). Inutilisé ici, mais obligatoire à l'assemblage.
  `seed` (facultatif) : autre tirage de la voix pour ce bloc, quand un mot parasite ou une diction ratée revient à chaque essai.
Écrit <dossier_voix>/<id>.wav (accéléré de `voicestudio.speed` de config.json) et affiche la durée de chaque bloc.
"""
import argparse, json, pathlib, subprocess, sys, urllib.request, wave

CONFIG = json.loads((pathlib.Path(__file__).resolve().parent.parent / "config.json").read_text())


def profile_id():
    """Id local du profil du présentateur : il diffère d'une machine à l'autre, on le cherche par nom."""
    vs = CONFIG["voicestudio"]
    try:
        with urllib.request.urlopen(vs["url"] + "/profiles", timeout=10) as r:
            profiles = json.load(r)
    except OSError:
        sys.exit(f"VoiceStudio injoignable sur {vs['url']}. L'app est-elle ouverte ?")
    ids = [p["id"] for p in profiles if p["name"] == vs["profile_name"]]
    if not ids:
        sys.exit(f"Pas de profil « {vs['profile_name']} » dans VoiceStudio : lance scripts/preflight.sh, il donne la marche à suivre.")
    return ids[0]


def generate(text, profile_id, out, seed):
    vs = CONFIG["voicestudio"]
    res = subprocess.run(
        ["curl", "-s", "--max-time", "900", "-X", "POST", vs["url"] + "/generate",  # un bloc prend moins de 5 min ; au-delà, VoiceStudio est bloqué
         "--form-string", f"text={text}", "-F", f"language={vs['language']}",
         "-F", f"profile_id={profile_id}", "-F", f"seed={seed}",
         "-o", str(out), "-w", "%{http_code} %{content_type}"],
        capture_output=True, text=True)
    status = res.stdout.strip()
    if res.returncode == 28:
        out.unlink(missing_ok=True)
        sys.exit("VoiceStudio n'a pas répondu en 15 min : quitte-le, rouvre-le, puis relance ce bloc avec --only.")
    if res.returncode != 0:
        sys.exit(f"VoiceStudio injoignable sur {vs['url']} (curl {res.returncode}). L'app est-elle ouverte ?")
    if not status.startswith("200 audio/"):
        detail = out.read_text(errors="replace") if out.exists() else ""
        out.unlink(missing_ok=True)
        sys.exit(f"Échec de la génération ({status}) : {detail}")
    speed_up(out, float(vs.get("speed", 1.0)))


def speed_up(wav, speed):
    """Accélère le WAV sur place de `speed` sans changer ni la hauteur ni la fréquence d'échantillonnage."""
    if speed == 1.0:
        return
    # Le champ « speed » de VoiceStudio est sans effet : on accélère après coup. atempo garde la hauteur ; la
    # fréquence d'échantillonnage n'est jamais modifiée (ni asetrate, ni -ar), sinon la voix devient aiguë.
    fast = wav.with_suffix(".fast.wav")
    res = subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", str(wav), "-filter:a", f"atempo={speed}", str(fast)])
    if res.returncode != 0:
        fast.unlink(missing_ok=True)
        sys.exit(f"ffmpeg a échoué à accélérer {wav.name} (code {res.returncode})")
    fast.replace(wav)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("script")
    p.add_argument("outdir")
    p.add_argument("--only", help="ids des blocs à régénérer, séparés par des virgules")
    a = p.parse_args()

    blocks = json.loads(pathlib.Path(a.script).read_text())
    only = set(a.only.split(",")) if a.only else None
    if only and only - {b["id"] for b in blocks}:
        sys.exit(f"Blocs inconnus : {', '.join(sorted(only - {b['id'] for b in blocks}))}")
    outdir = pathlib.Path(a.outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    pid = profile_id()

    for b in blocks:
        out = outdir / f"{b['id']}.wav"
        if only is None or b["id"] in only:
            generate(b["text"], pid, out, b.get("seed", CONFIG["voicestudio"]["seed"]))
        with wave.open(str(out)) as w:
            print(f"{b['id']}\t{w.getnframes() / w.getframerate():.2f} s")


if __name__ == "__main__":
    main()
